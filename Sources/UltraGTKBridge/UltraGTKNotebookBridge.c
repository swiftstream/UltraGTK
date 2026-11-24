#include "UltraGTKNotebookBridge.h"

#include <stdlib.h>

typedef struct UltraGTKNativeIdleGuard {
    gatomicrefcount references;
    GWeakRef emitter;
} UltraGTKNativeIdleGuard;

typedef enum UltraGTKNativeIdleLifecycle {
    ULTRA_GTK_NATIVE_IDLE_PENDING,
    ULTRA_GTK_NATIVE_IDLE_RUNNING,
    ULTRA_GTK_NATIVE_IDLE_FINISHED,
    ULTRA_GTK_NATIVE_IDLE_CANCELLED,
} UltraGTKNativeIdleLifecycle;

struct UltraGTKNativeIdleState {
    GMutex lock;
    guint references;
    UltraGTKNativeIdleLifecycle lifecycle;
    GSource *source;
    gboolean source_owner;
    gboolean registry_owner;
    gboolean callback_data_owner;
    UltraGTKNativeIdleCallback callback;
    UltraGTKNativeIdleContextDestroy context_destroy;
    gpointer context;
    GPtrArray *guards;
};

typedef struct UltraGTKNativeIdleSource {
    GSource source;
    UltraGTKNativeIdleState *state;
} UltraGTKNativeIdleSource;

G_LOCK_DEFINE_STATIC(ultra_gtk_native_idle_registry);
static GPtrArray *ultra_gtk_native_idle_registry;
static GPrivate ultra_gtk_native_scope_depth = G_PRIVATE_INIT(g_free);
static GPrivate ultra_gtk_native_active_emitters =
    G_PRIVATE_INIT((GDestroyNotify)g_ptr_array_unref);
static gboolean ultra_gtk_native_idle_fail_next_attach;
static guint ultra_gtk_native_idle_test_dispatch_vetoes;
static gint ultra_gtk_native_idle_test_callback_data_destroys;
static gint ultra_gtk_native_idle_test_source_finalizations;
static gint ultra_gtk_native_idle_test_typed_nested_marker_dispatches;
static gint ultra_gtk_native_idle_test_raw_nested_marker_dispatches;
static gint ultra_gtk_native_idle_test_idle_peer_dispatches;

static void ultra_gtk_native_idle_guard_unref(gpointer data);

static guint *ultra_gtk_native_scope_depth_storage(void) {
    guint *depth = g_private_get(&ultra_gtk_native_scope_depth);
    if (depth == NULL) {
        depth = g_new0(guint, 1);
        g_private_set(&ultra_gtk_native_scope_depth, depth);
    }
    return depth;
}

static GPtrArray *ultra_gtk_native_active_emitters_storage(void) {
    GPtrArray *emitters = g_private_get(&ultra_gtk_native_active_emitters);
    if (emitters == NULL) {
        emitters = g_ptr_array_new_with_free_func(
            ultra_gtk_native_idle_guard_unref
        );
        g_private_set(&ultra_gtk_native_active_emitters, emitters);
    }
    return emitters;
}

static UltraGTKNativeIdleGuard *ultra_gtk_native_idle_guard_new(GObject *emitter) {
    UltraGTKNativeIdleGuard *guard = g_new0(UltraGTKNativeIdleGuard, 1);
    g_atomic_ref_count_init(&guard->references);
    g_weak_ref_init(&guard->emitter, emitter);
    return guard;
}

static UltraGTKNativeIdleGuard *ultra_gtk_native_idle_guard_ref(
    UltraGTKNativeIdleGuard *guard
) {
    g_atomic_ref_count_inc(&guard->references);
    return guard;
}

static void ultra_gtk_native_idle_guard_unref(gpointer data) {
    UltraGTKNativeIdleGuard *guard = data;
    if (g_atomic_ref_count_dec(&guard->references)) {
        g_weak_ref_clear(&guard->emitter);
        g_free(guard);
    }
}

static void ultra_gtk_native_idle_state_ref(UltraGTKNativeIdleState *state) {
    g_mutex_lock(&state->lock);
    state->references += 1;
    g_mutex_unlock(&state->lock);
}

static void ultra_gtk_native_idle_state_unref(UltraGTKNativeIdleState *state) {
    gboolean should_free;
    g_mutex_lock(&state->lock);
    g_assert(state->references > 0);
    state->references -= 1;
    should_free = state->references == 0;
    g_mutex_unlock(&state->lock);
    if (!should_free) {
        return;
    }
    g_ptr_array_unref(state->guards);
    g_mutex_clear(&state->lock);
    g_free(state);
}

static GPtrArray *ultra_gtk_native_idle_guard_snapshot(
    UltraGTKNativeIdleState *state
) {
    GPtrArray *snapshot = g_ptr_array_new_with_free_func(
        ultra_gtk_native_idle_guard_unref
    );
    g_mutex_lock(&state->lock);
    if (state->lifecycle == ULTRA_GTK_NATIVE_IDLE_PENDING) {
        for (guint index = 0; index < state->guards->len; index += 1) {
            g_ptr_array_add(
                snapshot,
                ultra_gtk_native_idle_guard_ref(
                    g_ptr_array_index(state->guards, index)
                )
            );
        }
    }
    g_mutex_unlock(&state->lock);
    return snapshot;
}

static gboolean ultra_gtk_native_idle_has_live_invocation(
    UltraGTKNativeIdleState *state
) {
    gboolean found = FALSE;
    GPtrArray *guards = ultra_gtk_native_idle_guard_snapshot(state);
    for (guint index = 0; index < guards->len; index += 1) {
        UltraGTKNativeIdleGuard *guard = g_ptr_array_index(guards, index);
        GObject *emitter = g_weak_ref_get(&guard->emitter);
        if (emitter == NULL) {
            continue;
        }
        found = g_signal_get_invocation_hint(emitter) != NULL;
        g_object_unref(emitter);
        if (found) {
            break;
        }
    }
    g_ptr_array_unref(guards);
    return found;
}

static gboolean ultra_gtk_native_idle_gate(
    UltraGTKNativeIdleState *state,
    gboolean dispatch
) {
    const gint expected_depth = dispatch ? 1 : 0;
    if (g_main_depth() != expected_depth ||
        *ultra_gtk_native_scope_depth_storage() != 0 ||
        ultra_gtk_native_idle_has_live_invocation(state)) {
        return FALSE;
    }
    g_mutex_lock(&state->lock);
    const gboolean pending = state->lifecycle == ULTRA_GTK_NATIVE_IDLE_PENDING;
    g_mutex_unlock(&state->lock);
    return pending;
}

static gboolean ultra_gtk_native_idle_prepare(GSource *source, gint *timeout) {
    UltraGTKNativeIdleSource *idle_source = (UltraGTKNativeIdleSource *)source;
    *timeout = -1;
    return ultra_gtk_native_idle_gate(idle_source->state, FALSE);
}

static gboolean ultra_gtk_native_idle_check(GSource *source) {
    UltraGTKNativeIdleSource *idle_source = (UltraGTKNativeIdleSource *)source;
    return ultra_gtk_native_idle_gate(idle_source->state, FALSE);
}

static void ultra_gtk_native_idle_registry_remove(
    UltraGTKNativeIdleState *state
) {
    gboolean release_registry_owner = FALSE;
    G_LOCK(ultra_gtk_native_idle_registry);
    if (ultra_gtk_native_idle_registry != NULL) {
        for (guint index = 0; index < ultra_gtk_native_idle_registry->len; index += 1) {
            if (g_ptr_array_index(ultra_gtk_native_idle_registry, index) == state) {
                g_ptr_array_remove_index_fast(ultra_gtk_native_idle_registry, index);
                release_registry_owner = TRUE;
                break;
            }
        }
    }
    G_UNLOCK(ultra_gtk_native_idle_registry);
    if (release_registry_owner) {
        g_mutex_lock(&state->lock);
        state->registry_owner = FALSE;
        g_mutex_unlock(&state->lock);
        ultra_gtk_native_idle_state_unref(state);
    }
}

static gboolean ultra_gtk_native_idle_dispatch(
    GSource *source,
    GSourceFunc callback,
    gpointer user_data
) {
    (void)callback;
    (void)user_data;
    UltraGTKNativeIdleSource *idle_source = (UltraGTKNativeIdleSource *)source;
    UltraGTKNativeIdleState *state = idle_source->state;
    if (!ultra_gtk_native_idle_gate(state, TRUE)) {
        ultra_gtk_native_idle_test_dispatch_vetoes += 1;
        return G_SOURCE_CONTINUE;
    }

    g_mutex_lock(&state->lock);
    const gboolean admitted = state->lifecycle == ULTRA_GTK_NATIVE_IDLE_PENDING;
    if (admitted) {
        state->lifecycle = ULTRA_GTK_NATIVE_IDLE_RUNNING;
    }
    UltraGTKNativeIdleCallback callback_body = state->callback;
    gpointer context = state->context;
    g_mutex_unlock(&state->lock);
    if (!admitted) {
        return G_SOURCE_REMOVE;
    }

    if (callback_body != NULL) {
        callback_body(context);
    }

    GSource *owned_source = NULL;
    g_mutex_lock(&state->lock);
    if (state->lifecycle == ULTRA_GTK_NATIVE_IDLE_RUNNING) {
        state->lifecycle = ULTRA_GTK_NATIVE_IDLE_FINISHED;
    }
    if (state->source_owner) {
        state->source_owner = FALSE;
        owned_source = state->source;
        state->source = NULL;
    }
    g_mutex_unlock(&state->lock);
    ultra_gtk_native_idle_registry_remove(state);
    if (owned_source != NULL) {
        g_source_unref(owned_source);
    }
    return G_SOURCE_REMOVE;
}

static void ultra_gtk_native_idle_source_data_destroy(gpointer data) {
    UltraGTKNativeIdleState *state = data;
    gpointer context = NULL;
    UltraGTKNativeIdleContextDestroy context_destroy = NULL;
    g_mutex_lock(&state->lock);
    state->callback_data_owner = FALSE;
    if (state->context != NULL) {
        context = state->context;
        context_destroy = state->context_destroy;
        state->context = NULL;
        state->context_destroy = NULL;
    }
    if (state->lifecycle == ULTRA_GTK_NATIVE_IDLE_PENDING) {
        state->lifecycle = ULTRA_GTK_NATIVE_IDLE_CANCELLED;
    }
    g_mutex_unlock(&state->lock);
    ultra_gtk_native_idle_registry_remove(state);
    if (context_destroy != NULL) {
        context_destroy(context);
    }
    g_atomic_int_inc(&ultra_gtk_native_idle_test_callback_data_destroys);
    ultra_gtk_native_idle_state_unref(state);
}

static void ultra_gtk_native_idle_source_finalize(GSource *source) {
    UltraGTKNativeIdleSource *idle_source = (UltraGTKNativeIdleSource *)source;
    g_atomic_int_inc(&ultra_gtk_native_idle_test_source_finalizations);
    ultra_gtk_native_idle_state_unref(idle_source->state);
}

static GSourceFuncs ultra_gtk_native_idle_source_functions = {
    .prepare = ultra_gtk_native_idle_prepare,
    .check = ultra_gtk_native_idle_check,
    .dispatch = ultra_gtk_native_idle_dispatch,
    .finalize = ultra_gtk_native_idle_source_finalize,
};

void ultra_gtk_native_scope_enter(void) {
    *ultra_gtk_native_scope_depth_storage() += 1;
}

void ultra_gtk_native_scope_leave(void) {
    guint *depth = ultra_gtk_native_scope_depth_storage();
    g_assert(*depth > 0);
    *depth -= 1;
}

void ultra_gtk_native_idle_signal_enter(GObject *emitter) {
    if (emitter == NULL) {
        return;
    }
    UltraGTKNativeIdleGuard *guard = ultra_gtk_native_idle_guard_new(emitter);
    GPtrArray *active_emitters = ultra_gtk_native_active_emitters_storage();
    g_ptr_array_add(active_emitters, guard);

    G_LOCK(ultra_gtk_native_idle_registry);
    if (ultra_gtk_native_idle_registry != NULL) {
        for (guint index = 0; index < ultra_gtk_native_idle_registry->len; index += 1) {
            UltraGTKNativeIdleState *state = g_ptr_array_index(
                ultra_gtk_native_idle_registry,
                index
            );
            g_mutex_lock(&state->lock);
            if (state->lifecycle == ULTRA_GTK_NATIVE_IDLE_PENDING) {
                g_ptr_array_add(
                    state->guards,
                    ultra_gtk_native_idle_guard_ref(guard)
                );
            }
            g_mutex_unlock(&state->lock);
        }
    }
    G_UNLOCK(ultra_gtk_native_idle_registry);
}

void ultra_gtk_native_idle_signal_leave(void) {
    GPtrArray *active_emitters = g_private_get(&ultra_gtk_native_active_emitters);
    if (active_emitters == NULL || active_emitters->len == 0) {
        return;
    }
    g_ptr_array_remove_index(active_emitters, active_emitters->len - 1);
}

static void ultra_gtk_native_idle_register(
    UltraGTKNativeIdleState *state
) {
    GPtrArray *active_emitters = g_private_get(&ultra_gtk_native_active_emitters);
    if (active_emitters != NULL) {
        for (guint index = 0; index < active_emitters->len; index += 1) {
            g_ptr_array_add(
                state->guards,
                ultra_gtk_native_idle_guard_ref(
                    g_ptr_array_index(active_emitters, index)
                )
            );
        }
    }
    G_LOCK(ultra_gtk_native_idle_registry);
    if (ultra_gtk_native_idle_registry == NULL) {
        ultra_gtk_native_idle_registry = g_ptr_array_new();
    }
    g_mutex_lock(&state->lock);
    state->registry_owner = TRUE;
    state->references += 1;
    g_mutex_unlock(&state->lock);
    g_ptr_array_add(ultra_gtk_native_idle_registry, state);
    G_UNLOCK(ultra_gtk_native_idle_registry);
}

UltraGTKNativeIdleState *ultra_gtk_native_idle_schedule(
    UltraGTKNativeIdleCallback callback,
    gpointer context,
    UltraGTKNativeIdleContextDestroy context_destroy
) {
    UltraGTKNativeIdleState *state = g_new0(UltraGTKNativeIdleState, 1);
    if (state == NULL) {
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        return NULL;
    }
    g_mutex_init(&state->lock);
    state->references = 1; /* Returned handle, or temporary setup owner. */
    state->lifecycle = ULTRA_GTK_NATIVE_IDLE_PENDING;
    state->callback = callback;
    state->context_destroy = context_destroy;
    state->context = context;
    state->guards = g_ptr_array_new_with_free_func(
        ultra_gtk_native_idle_guard_unref
    );

    GSource *source = g_source_new(
        &ultra_gtk_native_idle_source_functions,
        sizeof(UltraGTKNativeIdleSource)
    );
    if (source == NULL) {
        context_destroy(context);
        state->context = NULL;
        ultra_gtk_native_idle_state_unref(state);
        return NULL;
    }
    UltraGTKNativeIdleSource *idle_source = (UltraGTKNativeIdleSource *)source;
    idle_source->state = state;
    ultra_gtk_native_idle_state_ref(state); /* Readiness hooks through source finalization. */
    state->source = source;
    state->source_owner = TRUE;
    state->callback_data_owner = TRUE;
    state->references += 1; /* Source callback data. */
    g_source_set_can_recurse(source, FALSE);
    g_source_set_priority(source, G_PRIORITY_DEFAULT_IDLE);
    g_source_set_callback(
        source,
        NULL,
        state,
        ultra_gtk_native_idle_source_data_destroy
    );
    ultra_gtk_native_idle_register(state);

    gboolean fail_attach = FALSE;
    G_LOCK(ultra_gtk_native_idle_registry);
    if (ultra_gtk_native_idle_fail_next_attach) {
        ultra_gtk_native_idle_fail_next_attach = FALSE;
        fail_attach = TRUE;
    }
    G_UNLOCK(ultra_gtk_native_idle_registry);
    const guint source_id = fail_attach
        ? 0
        : g_source_attach(source, g_main_context_default());
    if (source_id == 0) {
        ultra_gtk_native_idle_cancel(state);
        ultra_gtk_native_idle_state_unref(state);
        return NULL;
    }
    return state;
}

void ultra_gtk_native_idle_cancel(UltraGTKNativeIdleState *state) {
    if (state == NULL) {
        return;
    }
    GSource *source = NULL;
    g_mutex_lock(&state->lock);
    if (state->lifecycle == ULTRA_GTK_NATIVE_IDLE_PENDING) {
        state->lifecycle = ULTRA_GTK_NATIVE_IDLE_CANCELLED;
        if (state->source_owner) {
            state->source_owner = FALSE;
            source = state->source;
            state->source = NULL;
        }
    }
    g_mutex_unlock(&state->lock);
    ultra_gtk_native_idle_registry_remove(state);
    if (source != NULL) {
        g_source_destroy(source);
        g_source_unref(source);
    }
}

void ultra_gtk_native_idle_release(UltraGTKNativeIdleState *state) {
    if (state != NULL) {
        ultra_gtk_native_idle_state_unref(state);
    }
}

void ultra_gtk_native_idle_test_fail_next_attach(void) {
    G_LOCK(ultra_gtk_native_idle_registry);
    ultra_gtk_native_idle_fail_next_attach = TRUE;
    G_UNLOCK(ultra_gtk_native_idle_registry);
}

guint ultra_gtk_native_idle_test_scope_depth(void) {
    return *ultra_gtk_native_scope_depth_storage();
}

void ultra_gtk_native_idle_test_reset_dispatch_veto_count(void) {
    ultra_gtk_native_idle_test_dispatch_vetoes = 0;
}

guint ultra_gtk_native_idle_test_dispatch_veto_count(void) {
    return ultra_gtk_native_idle_test_dispatch_vetoes;
}

void ultra_gtk_native_idle_test_reset_source_lifetime_counts(void) {
    g_atomic_int_set(&ultra_gtk_native_idle_test_callback_data_destroys, 0);
    g_atomic_int_set(&ultra_gtk_native_idle_test_source_finalizations, 0);
}

guint ultra_gtk_native_idle_test_callback_data_destroy_count(void) {
    return (guint)g_atomic_int_get(&ultra_gtk_native_idle_test_callback_data_destroys);
}

guint ultra_gtk_native_idle_test_source_finalization_count(void) {
    return (guint)g_atomic_int_get(&ultra_gtk_native_idle_test_source_finalizations);
}

static gboolean ultra_gtk_native_idle_test_typed_nested_marker(gpointer data) {
    (void)data;
    g_atomic_int_inc(&ultra_gtk_native_idle_test_typed_nested_marker_dispatches);
    return G_SOURCE_REMOVE;
}

static gboolean ultra_gtk_native_idle_test_raw_nested_marker(gpointer data) {
    (void)data;
    g_atomic_int_inc(&ultra_gtk_native_idle_test_raw_nested_marker_dispatches);
    return G_SOURCE_REMOVE;
}

static gboolean ultra_gtk_native_idle_test_idle_peer(gpointer data) {
    (void)data;
    g_atomic_int_inc(&ultra_gtk_native_idle_test_idle_peer_dispatches);
    return G_SOURCE_REMOVE;
}

void ultra_gtk_native_idle_test_reset_recursion_markers(void) {
    g_atomic_int_set(&ultra_gtk_native_idle_test_typed_nested_marker_dispatches, 0);
    g_atomic_int_set(&ultra_gtk_native_idle_test_raw_nested_marker_dispatches, 0);
    g_atomic_int_set(&ultra_gtk_native_idle_test_idle_peer_dispatches, 0);
}

guint ultra_gtk_native_idle_test_typed_nested_marker_dispatch_count(void) {
    return (guint)g_atomic_int_get(&ultra_gtk_native_idle_test_typed_nested_marker_dispatches);
}

guint ultra_gtk_native_idle_test_raw_nested_marker_dispatch_count(void) {
    return (guint)g_atomic_int_get(&ultra_gtk_native_idle_test_raw_nested_marker_dispatches);
}

guint ultra_gtk_native_idle_test_idle_peer_dispatch_count(void) {
    return (guint)g_atomic_int_get(&ultra_gtk_native_idle_test_idle_peer_dispatches);
}

gint ultra_gtk_native_idle_test_main_depth(void) {
    return g_main_depth();
}

void ultra_gtk_native_idle_test_schedule_typed_nested_marker(void) {
    g_idle_add_full(
        G_PRIORITY_DEFAULT_IDLE,
        ultra_gtk_native_idle_test_typed_nested_marker,
        NULL,
        NULL
    );
}

void ultra_gtk_native_idle_test_schedule_raw_nested_marker(void) {
    g_idle_add_full(
        G_PRIORITY_DEFAULT_IDLE,
        ultra_gtk_native_idle_test_raw_nested_marker,
        NULL,
        NULL
    );
}

void ultra_gtk_native_idle_test_schedule_idle_peer(void) {
    g_idle_add_full(
        G_PRIORITY_DEFAULT_IDLE,
        ultra_gtk_native_idle_test_idle_peer,
        NULL,
        NULL
    );
}

static gboolean ultra_gtk_native_idle_test_enter_scope(gpointer context) {
    (void)context;
    ultra_gtk_native_scope_enter();
    return G_SOURCE_REMOVE;
}

static gboolean ultra_gtk_native_idle_test_leave_scope(gpointer context) {
    (void)context;
    ultra_gtk_native_scope_leave();
    return G_SOURCE_REMOVE;
}

guint ultra_gtk_native_idle_test_add_scope_enter_source(void) {
    return g_idle_add_full(
        G_PRIORITY_DEFAULT_IDLE,
        ultra_gtk_native_idle_test_enter_scope,
        NULL,
        NULL
    );
}

guint ultra_gtk_native_idle_test_add_scope_leave_source(void) {
    return g_idle_add_full(
        G_PRIORITY_DEFAULT_IDLE,
        ultra_gtk_native_idle_test_leave_scope,
        NULL,
        NULL
    );
}

typedef struct UltraGTKNotebookLateSignalContext {
    UltraGTKNotebookIdleTestObserver observer;
    gpointer context;
} UltraGTKNotebookLateSignalContext;

typedef struct UltraGTKNotebookSourceEmission {
    GtkNotebook *notebook;
    GtkWidget *page;
    guint page_num;
} UltraGTKNotebookSourceEmission;

static void ultra_gtk_notebook_test_late_page_added(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num,
    gpointer user_data
) {
    (void)page;
    (void)page_num;
    UltraGTKNotebookLateSignalContext *context = user_data;
    const gint marker_count_before = g_atomic_int_get(
        &ultra_gtk_native_idle_test_raw_nested_marker_dispatches
    );
    ultra_gtk_native_idle_test_schedule_raw_nested_marker();
    gboolean recursed = FALSE;
    for (guint turn = 0;
         turn < 32 &&
             g_atomic_int_get(&ultra_gtk_native_idle_test_raw_nested_marker_dispatches) == marker_count_before;
         turn++) {
        recursed |= g_main_context_iteration(g_main_context_default(), FALSE);
    }
    context->observer(
        context->context,
        recursed,
        g_main_depth(),
        g_signal_get_invocation_hint(G_OBJECT(notebook)) != NULL,
        ultra_gtk_native_idle_test_scope_depth()
    );
}

static void ultra_gtk_notebook_test_late_signal_context_destroy(
    gpointer data,
    GClosure *closure
) {
    (void)closure;
    g_free(data);
}

static gboolean ultra_gtk_notebook_test_emit_page_added_from_source(
    gpointer data
) {
    UltraGTKNotebookSourceEmission *emission = data;
    g_signal_emit_by_name(
        emission->notebook,
        "page-added",
        emission->page,
        emission->page_num
    );
    return G_SOURCE_REMOVE;
}

static void ultra_gtk_notebook_test_source_emission_destroy(gpointer data) {
    g_free(data);
}

guint ultra_gtk_notebook_test_schedule_page_added_source(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num
) {
    UltraGTKNotebookSourceEmission *emission = g_new0(
        UltraGTKNotebookSourceEmission,
        1
    );
    if (emission == NULL) {
        return 0;
    }
    emission->notebook = notebook;
    emission->page = page;
    emission->page_num = page_num;
    return g_idle_add_full(
        G_PRIORITY_HIGH,
        ultra_gtk_notebook_test_emit_page_added_from_source,
        emission,
        ultra_gtk_notebook_test_source_emission_destroy
    );
}

gulong ultra_gtk_notebook_test_connect_late_page_added(
    GtkNotebook *notebook,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
) {
    UltraGTKNotebookLateSignalContext *closure_context = g_new0(
        UltraGTKNotebookLateSignalContext,
        1
    );
    if (closure_context == NULL) {
        return 0;
    }
    closure_context->observer = observer;
    closure_context->context = context;
    return g_signal_connect_data(
        notebook,
        "page-added",
        G_CALLBACK(ultra_gtk_notebook_test_late_page_added),
        closure_context,
        ultra_gtk_notebook_test_late_signal_context_destroy,
        0
    );
}

void ultra_gtk_notebook_test_emit_page_added(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num
) {
    g_signal_emit_by_name(notebook, "page-added", page, page_num);
}

void ultra_gtk_notebook_test_emit_page_added_scoped_tail_iteration(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
) {
    ultra_gtk_native_scope_enter();
    g_signal_emit_by_name(notebook, "page-added", page, page_num);
    const gint depth = g_main_depth();
    const gboolean has_hint = g_signal_get_invocation_hint(G_OBJECT(notebook)) != NULL;
    const guint scoped_depth = ultra_gtk_native_idle_test_scope_depth();
    (void)g_main_context_iteration(g_main_context_default(), FALSE);
    observer(context, TRUE, depth, has_hint, scoped_depth);
    ultra_gtk_native_scope_leave();
}

GtkNotebook *ultra_gtk_notebook_new(void) {
    GtkWidget *widget = gtk_notebook_new();
    return widget == NULL ? NULL : GTK_NOTEBOOK(widget);
}

GtkNotebook *ultra_gtk_notebook_test_emit_create_window(
    GtkNotebook *notebook,
    GtkWidget *page
) {
    GtkNotebook *destination = NULL;
    g_signal_emit_by_name(notebook, "create-window", page, &destination);
    return destination;
}

typedef enum UltraGTKNotebookSignalKind {
    ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_ADDED,
    ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_REMOVED,
    ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_REORDERED,
    ULTRA_GTK_NOTEBOOK_SIGNAL_SWITCH_PAGE,
    ULTRA_GTK_NOTEBOOK_SIGNAL_CREATE_WINDOW,
    ULTRA_GTK_NOTEBOOK_SIGNAL_CLOSE_REQUEST,
} UltraGTKNotebookSignalKind;

typedef enum UltraGTKNotebookSignalLogicalState {
    ULTRA_GTK_NOTEBOOK_SIGNAL_CONNECTED,
    ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_PENDING,
    ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECTED,
} UltraGTKNotebookSignalLogicalState;

typedef union UltraGTKNotebookSignalCallback {
    UltraGTKNotebookPageSignalCallback page;
    UltraGTKNotebookCreateWindowCallback create_window;
    UltraGTKWindowCloseRequestCallback close_request;
} UltraGTKNotebookSignalCallback;

struct UltraGTKNotebookSignalConnectionState {
    GMutex lock;
    UltraGTKNotebookSignalKind kind;
    UltraGTKNotebookSignalLogicalState logical_state;
    gpointer emitter;
    gulong handler_id;
    gboolean emitter_valid;
    gboolean native_handler_owned;
    gboolean wrapper_owned;
    gboolean context_owned;
    gboolean context_release_pending;
    gboolean physical_disconnect_claimed;
    gboolean final_free_claimed;
    guint callback_depth;
    guint pending_lease_count;
    guint work_depth;
    UltraGTKNotebookSignalCallback callback;
    UltraGTKNotebookSignalContextDestroy context_destroy;
    gpointer context;
};

static gboolean
ultra_gtk_notebook_signal_should_free_locked(
    UltraGTKNotebookSignalConnectionState *state
) {
    if (state->final_free_claimed || state->wrapper_owned ||
        state->native_handler_owned || state->context_owned ||
        state->context_release_pending || state->callback_depth != 0 ||
        state->pending_lease_count != 0 || state->work_depth != 0) {
        return FALSE;
    }
    state->final_free_claimed = TRUE;
    return TRUE;
}

static void
ultra_gtk_notebook_signal_free_state(
    UltraGTKNotebookSignalConnectionState *state
) {
    g_mutex_clear(&state->lock);
    free(state);
}

static void
ultra_gtk_notebook_signal_finish_work(
    UltraGTKNotebookSignalConnectionState *state
) {
    gboolean should_free;
    g_mutex_lock(&state->lock);
    g_assert(state->work_depth > 0);
    state->work_depth -= 1;
    should_free = ultra_gtk_notebook_signal_should_free_locked(state);
    g_mutex_unlock(&state->lock);
    if (should_free) {
        ultra_gtk_notebook_signal_free_state(state);
    }
}

static gboolean
ultra_gtk_notebook_signal_claim_context_release_locked(
    UltraGTKNotebookSignalConnectionState *state,
    gpointer *context,
    UltraGTKNotebookSignalContextDestroy *context_destroy
) {
    if (!state->context_owned || !state->context_release_pending ||
        state->callback_depth != 0) {
        return FALSE;
    }
    state->context_owned = FALSE;
    state->context_release_pending = FALSE;
    state->work_depth += 1;
    *context = state->context;
    *context_destroy = state->context_destroy;
    state->context = NULL;
    state->context_destroy = NULL;
    return TRUE;
}

static void
ultra_gtk_notebook_signal_release_context_and_finish_work(
    UltraGTKNotebookSignalConnectionState *state,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
) {
    if (context_destroy != NULL) {
        context_destroy(context);
    }
    ultra_gtk_notebook_signal_finish_work(state);
}

static void
ultra_gtk_notebook_signal_destroy_notify(
    gpointer user_data,
    GClosure *closure
) {
    (void)closure;
    UltraGTKNotebookSignalConnectionState *state = user_data;
    gpointer context = NULL;
    UltraGTKNotebookSignalContextDestroy context_destroy = NULL;
    gboolean release_context;

    g_mutex_lock(&state->lock);
    state->work_depth += 1;
    state->emitter_valid = FALSE;
    state->native_handler_owned = FALSE;
    state->logical_state = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECTED;
    state->context_release_pending = state->context_owned;
    release_context = ultra_gtk_notebook_signal_claim_context_release_locked(
        state,
        &context,
        &context_destroy
    );
    g_mutex_unlock(&state->lock);

    if (release_context) {
        ultra_gtk_notebook_signal_release_context_and_finish_work(
            state,
            context,
            context_destroy
        );
    }
    ultra_gtk_notebook_signal_finish_work(state);
}

static gboolean
ultra_gtk_notebook_signal_begin_callback(
    UltraGTKNotebookSignalConnectionState *state,
    UltraGTKNotebookSignalKind kind,
    gpointer *context,
    UltraGTKNotebookSignalCallback *callback
) {
    gboolean admitted = FALSE;
    g_mutex_lock(&state->lock);
    if (state->logical_state == ULTRA_GTK_NOTEBOOK_SIGNAL_CONNECTED &&
        state->emitter_valid && state->native_handler_owned &&
        state->context_owned && state->kind == kind) {
        state->callback_depth += 1;
        *context = state->context;
        *callback = state->callback;
        admitted = TRUE;
    }
    g_mutex_unlock(&state->lock);
    return admitted;
}

static void
ultra_gtk_notebook_signal_finish_callback(
    UltraGTKNotebookSignalConnectionState *state
) {
    gpointer context = NULL;
    UltraGTKNotebookSignalContextDestroy context_destroy = NULL;
    gboolean release_context;
    g_mutex_lock(&state->lock);
    g_assert(state->callback_depth > 0);
    state->callback_depth -= 1;
    release_context = ultra_gtk_notebook_signal_claim_context_release_locked(
        state,
        &context,
        &context_destroy
    );
    g_mutex_unlock(&state->lock);
    if (release_context) {
        ultra_gtk_notebook_signal_release_context_and_finish_work(
            state,
            context,
            context_destroy
        );
    }
}

static void
ultra_gtk_notebook_signal_page_added_thunk(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num,
    gpointer user_data
) {
    UltraGTKNotebookSignalConnectionState *state = user_data;
    gpointer context = NULL;
    UltraGTKNotebookSignalCallback callback = {0};
    if (!ultra_gtk_notebook_signal_begin_callback(
            state,
            ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_ADDED,
            &context,
            &callback)) {
        return;
    }
    ultra_gtk_native_scope_enter();
    ultra_gtk_native_idle_signal_enter(G_OBJECT(notebook));
    callback.page(context, page, page_num);
    ultra_gtk_native_idle_signal_leave();
    ultra_gtk_native_scope_leave();
    ultra_gtk_notebook_signal_finish_callback(state);
}

static void
ultra_gtk_notebook_signal_page_removed_thunk(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num,
    gpointer user_data
) {
    UltraGTKNotebookSignalConnectionState *state = user_data;
    gpointer context = NULL;
    UltraGTKNotebookSignalCallback callback = {0};
    if (!ultra_gtk_notebook_signal_begin_callback(
            state,
            ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_REMOVED,
            &context,
            &callback)) {
        return;
    }
    ultra_gtk_native_scope_enter();
    ultra_gtk_native_idle_signal_enter(G_OBJECT(notebook));
    callback.page(context, page, page_num);
    ultra_gtk_native_idle_signal_leave();
    ultra_gtk_native_scope_leave();
    ultra_gtk_notebook_signal_finish_callback(state);
}

static void
ultra_gtk_notebook_signal_page_reordered_thunk(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num,
    gpointer user_data
) {
    UltraGTKNotebookSignalConnectionState *state = user_data;
    gpointer context = NULL;
    UltraGTKNotebookSignalCallback callback = {0};
    if (!ultra_gtk_notebook_signal_begin_callback(
            state,
            ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_REORDERED,
            &context,
            &callback)) {
        return;
    }
    ultra_gtk_native_scope_enter();
    ultra_gtk_native_idle_signal_enter(G_OBJECT(notebook));
    callback.page(context, page, page_num);
    ultra_gtk_native_idle_signal_leave();
    ultra_gtk_native_scope_leave();
    ultra_gtk_notebook_signal_finish_callback(state);
}

static void
ultra_gtk_notebook_signal_switch_page_thunk(
    GtkNotebook *notebook,
    GtkWidget *page,
    guint page_num,
    gpointer user_data
) {
    UltraGTKNotebookSignalConnectionState *state = user_data;
    gpointer context = NULL;
    UltraGTKNotebookSignalCallback callback = {0};
    if (!ultra_gtk_notebook_signal_begin_callback(
            state,
            ULTRA_GTK_NOTEBOOK_SIGNAL_SWITCH_PAGE,
            &context,
            &callback)) {
        return;
    }
    ultra_gtk_native_scope_enter();
    ultra_gtk_native_idle_signal_enter(G_OBJECT(notebook));
    callback.page(context, page, page_num);
    ultra_gtk_native_idle_signal_leave();
    ultra_gtk_native_scope_leave();
    ultra_gtk_notebook_signal_finish_callback(state);
}

static GtkNotebook *
ultra_gtk_notebook_signal_create_window_thunk(
    GtkNotebook *notebook,
    GtkWidget *page,
    gpointer user_data
) {
    (void)notebook;
    UltraGTKNotebookSignalConnectionState *state = user_data;
    gpointer context = NULL;
    UltraGTKNotebookSignalCallback callback = {0};
    if (!ultra_gtk_notebook_signal_begin_callback(
            state,
            ULTRA_GTK_NOTEBOOK_SIGNAL_CREATE_WINDOW,
            &context,
            &callback)) {
        return NULL;
    }
    ultra_gtk_native_scope_enter();
    ultra_gtk_native_idle_signal_enter(G_OBJECT(notebook));
    GtkNotebook *destination = callback.create_window(context, page);
    ultra_gtk_native_idle_signal_leave();
    ultra_gtk_native_scope_leave();
    ultra_gtk_notebook_signal_finish_callback(state);
    return destination;
}

static gboolean
ultra_gtk_notebook_signal_close_request_thunk(
    GtkWindow *window,
    gpointer user_data
) {
    UltraGTKNotebookSignalConnectionState *state = user_data;
    gpointer context = NULL;
    UltraGTKNotebookSignalCallback callback = {0};
    if (!ultra_gtk_notebook_signal_begin_callback(
            state,
            ULTRA_GTK_NOTEBOOK_SIGNAL_CLOSE_REQUEST,
            &context,
            &callback)) {
        return FALSE;
    }
    ultra_gtk_native_scope_enter();
    ultra_gtk_native_idle_signal_enter(G_OBJECT(window));
    gboolean stop_default = callback.close_request(context);
    ultra_gtk_native_idle_signal_leave();
    ultra_gtk_native_scope_leave();
    ultra_gtk_notebook_signal_finish_callback(state);
    return stop_default;
}

static UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_common(
    gpointer emitter,
    const gchar *signal_name,
    GCallback native_callback,
    UltraGTKNotebookSignalKind kind,
    UltraGTKNotebookSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
) {
    UltraGTKNotebookSignalConnectionState *state =
        calloc(1, sizeof(UltraGTKNotebookSignalConnectionState));
    if (state == NULL) {
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        return NULL;
    }

    g_mutex_init(&state->lock);
    state->kind = kind;
    state->logical_state = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECTED;
    state->emitter = emitter;
    state->emitter_valid = TRUE;
    state->wrapper_owned = TRUE;
    state->context_owned = TRUE;
    state->callback = callback;
    state->context_destroy = context_destroy;
    state->context = context;

    if (emitter == NULL || g_signal_lookup(signal_name, G_OBJECT_TYPE(emitter)) == 0) {
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        g_mutex_clear(&state->lock);
        free(state);
        return NULL;
    }

    gulong handler_id = g_signal_connect_data(
        emitter,
        signal_name,
        native_callback,
        state,
        ultra_gtk_notebook_signal_destroy_notify,
        0
    );

    if (handler_id == 0) {
        gpointer released_context = NULL;
        UltraGTKNotebookSignalContextDestroy released_context_destroy = NULL;
        gboolean release_context;
        g_mutex_lock(&state->lock);
        state->work_depth += 1;
        state->emitter_valid = FALSE;
        state->wrapper_owned = FALSE;
        state->context_release_pending = TRUE;
        release_context = ultra_gtk_notebook_signal_claim_context_release_locked(
            state,
            &released_context,
            &released_context_destroy
        );
        g_mutex_unlock(&state->lock);
        if (release_context) {
            ultra_gtk_notebook_signal_release_context_and_finish_work(
                state,
                released_context,
                released_context_destroy
            );
        }
        ultra_gtk_notebook_signal_finish_work(state);
        return NULL;
    }

    g_mutex_lock(&state->lock);
    state->logical_state = ULTRA_GTK_NOTEBOOK_SIGNAL_CONNECTED;
    state->handler_id = handler_id;
    state->native_handler_owned = TRUE;
    g_mutex_unlock(&state->lock);
    return state;
}

static UltraGTKNotebookSignalCallback
ultra_gtk_notebook_page_callback(
    UltraGTKNotebookPageSignalCallback callback
) {
    UltraGTKNotebookSignalCallback result = {0};
    result.page = callback;
    return result;
}

UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_page_added(
    GtkNotebook *notebook,
    UltraGTKNotebookPageSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
) {
    return ultra_gtk_notebook_signal_connect_common(
        notebook,
        "page-added",
        G_CALLBACK(ultra_gtk_notebook_signal_page_added_thunk),
        ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_ADDED,
        ultra_gtk_notebook_page_callback(callback),
        context,
        context_destroy
    );
}

UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_page_removed(
    GtkNotebook *notebook,
    UltraGTKNotebookPageSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
) {
    return ultra_gtk_notebook_signal_connect_common(
        notebook,
        "page-removed",
        G_CALLBACK(ultra_gtk_notebook_signal_page_removed_thunk),
        ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_REMOVED,
        ultra_gtk_notebook_page_callback(callback),
        context,
        context_destroy
    );
}

UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_page_reordered(
    GtkNotebook *notebook,
    UltraGTKNotebookPageSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
) {
    return ultra_gtk_notebook_signal_connect_common(
        notebook,
        "page-reordered",
        G_CALLBACK(ultra_gtk_notebook_signal_page_reordered_thunk),
        ULTRA_GTK_NOTEBOOK_SIGNAL_PAGE_REORDERED,
        ultra_gtk_notebook_page_callback(callback),
        context,
        context_destroy
    );
}

UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_switch_page(
    GtkNotebook *notebook,
    UltraGTKNotebookPageSignalCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
) {
    return ultra_gtk_notebook_signal_connect_common(
        notebook,
        "switch-page",
        G_CALLBACK(ultra_gtk_notebook_signal_switch_page_thunk),
        ULTRA_GTK_NOTEBOOK_SIGNAL_SWITCH_PAGE,
        ultra_gtk_notebook_page_callback(callback),
        context,
        context_destroy
    );
}

UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_create_window(
    GtkNotebook *notebook,
    UltraGTKNotebookCreateWindowCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
) {
    UltraGTKNotebookSignalCallback callback_union = {0};
    callback_union.create_window = callback;
    return ultra_gtk_notebook_signal_connect_common(
        notebook,
        "create-window",
        G_CALLBACK(ultra_gtk_notebook_signal_create_window_thunk),
        ULTRA_GTK_NOTEBOOK_SIGNAL_CREATE_WINDOW,
        callback_union,
        context,
        context_destroy
    );
}

UltraGTKNotebookSignalConnectionState *
ultra_gtk_notebook_signal_connect_close_request(
    GtkWindow *window,
    UltraGTKWindowCloseRequestCallback callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
) {
    UltraGTKNotebookSignalCallback callback_union = {0};
    callback_union.close_request = callback;
    return ultra_gtk_notebook_signal_connect_common(
        window,
        "close-request",
        G_CALLBACK(ultra_gtk_notebook_signal_close_request_thunk),
        ULTRA_GTK_NOTEBOOK_SIGNAL_CLOSE_REQUEST,
        callback_union,
        context,
        context_destroy
    );
}

void
ultra_gtk_notebook_signal_disconnect_now(
    UltraGTKNotebookSignalConnectionState *state
) {
    gpointer emitter = NULL;
    gulong handler_id = 0;
    gboolean disconnect = FALSE;

    g_mutex_lock(&state->lock);
    state->work_depth += 1;
    state->logical_state = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECTED;
    if (state->emitter_valid && state->native_handler_owned &&
        state->handler_id != 0 && !state->physical_disconnect_claimed) {
        state->physical_disconnect_claimed = TRUE;
        emitter = state->emitter;
        handler_id = state->handler_id;
        disconnect = TRUE;
    }
    g_mutex_unlock(&state->lock);

    if (disconnect) {
        g_signal_handler_disconnect(emitter, handler_id);
    }
    ultra_gtk_notebook_signal_finish_work(state);
}

UltraGTKNotebookSignalDisconnectResult
ultra_gtk_notebook_signal_begin_async_disconnect(
    UltraGTKNotebookSignalConnectionState *state
) {
    UltraGTKNotebookSignalDisconnectResult result;
    g_mutex_lock(&state->lock);
    if (state->logical_state == ULTRA_GTK_NOTEBOOK_SIGNAL_CONNECTED) {
        state->logical_state = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_PENDING;
        state->pending_lease_count += 1;
        result = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_ACQUIRED;
    } else if (state->logical_state == ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_PENDING) {
        result = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_COALESCED;
    } else {
        result = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_NO_WORK;
    }
    g_mutex_unlock(&state->lock);
    return result;
}

gboolean
ultra_gtk_notebook_signal_rollback_registration(
    UltraGTKNotebookSignalConnectionState *state
) {
    gboolean restored = FALSE;
    g_mutex_lock(&state->lock);
    if (state->logical_state == ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_PENDING &&
        state->wrapper_owned && state->emitter_valid &&
        state->native_handler_owned && !state->physical_disconnect_claimed) {
        state->logical_state = ULTRA_GTK_NOTEBOOK_SIGNAL_CONNECTED;
        restored = TRUE;
    } else if (state->logical_state == ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_PENDING) {
        state->logical_state = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECTED;
    }
    g_mutex_unlock(&state->lock);
    return restored;
}

void
ultra_gtk_notebook_signal_execute_pending_disconnect(
    UltraGTKNotebookSignalConnectionState *state
) {
    gpointer emitter = NULL;
    gulong handler_id = 0;
    gboolean disconnect = FALSE;

    g_mutex_lock(&state->lock);
    state->work_depth += 1;
    if (state->logical_state == ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECT_PENDING) {
        state->logical_state = ULTRA_GTK_NOTEBOOK_SIGNAL_DISCONNECTED;
    }
    if (state->emitter_valid && state->native_handler_owned &&
        state->handler_id != 0 && !state->physical_disconnect_claimed) {
        state->physical_disconnect_claimed = TRUE;
        emitter = state->emitter;
        handler_id = state->handler_id;
        disconnect = TRUE;
    }
    g_mutex_unlock(&state->lock);

    if (disconnect) {
        g_signal_handler_disconnect(emitter, handler_id);
    }
    ultra_gtk_notebook_signal_finish_work(state);
}

void
ultra_gtk_notebook_signal_release_pending_lease(
    UltraGTKNotebookSignalConnectionState *state
) {
    gboolean should_free;
    g_mutex_lock(&state->lock);
    if (state->pending_lease_count != 0) {
        state->pending_lease_count -= 1;
    }
    should_free = ultra_gtk_notebook_signal_should_free_locked(state);
    g_mutex_unlock(&state->lock);
    if (should_free) {
        ultra_gtk_notebook_signal_free_state(state);
    }
}

void
ultra_gtk_notebook_signal_release_wrapper_owner(
    UltraGTKNotebookSignalConnectionState *state
) {
    gboolean should_free;
    g_mutex_lock(&state->lock);
    state->wrapper_owned = FALSE;
    should_free = ultra_gtk_notebook_signal_should_free_locked(state);
    g_mutex_unlock(&state->lock);
    if (should_free) {
        ultra_gtk_notebook_signal_free_state(state);
    }
}

/* Semantic notebook tear-out observer. The motion controller is attached to the
 * source GtkRoot and never accepts a drop; it only observes GTK's public drag
 * objects and their terminal signals. */
struct UltraGTKNotebookTearOutState {
    GtkNotebook *notebook;
    GtkWidget *root;
    GtkDropControllerMotion *motion;
    GdkDrag *drag;
    GtkWidget *page;
    UltraGTKNotebookTearOutCreateCallback create_callback;
    UltraGTKNotebookTearOutFallbackCallback fallback_callback;
    UltraGTKNotebookSignalContextDestroy context_destroy;
    gpointer context;
    gulong create_handler;
    gulong page_added_handler;
    gulong page_removed_handler;
    gulong enter_handler;
    gulong motion_handler;
    gulong leave_handler;
    gulong cancel_handler;
    gulong drop_performed_handler;
    gulong dnd_finished_handler;
    guint64 generation;
    guint dispatch_depth;
    gboolean active;
    gboolean closing;
    gboolean left_root;
    gboolean drop_performed;
    gboolean dnd_finished;
    gboolean native_handled;
    gboolean page_changed;
    gboolean pending;
    gboolean claimed;
    gboolean claim_dispatch_active;
    gboolean clear_deferred;
};

static void ultra_gtk_notebook_tear_out_finish_dispatch(
    UltraGTKNotebookTearOutState *state
);

static void
ultra_gtk_notebook_tear_out_clear_drag(UltraGTKNotebookTearOutState *state)
{
    /* Keep the exact generation, child and drag alive across user callbacks.
     * Terminal notifications may invalidate a claim but cannot free its inputs. */
    if (state->claim_dispatch_active) {
        state->clear_deferred = TRUE;
        return;
    }
    if (state->drag != NULL) {
        if (state->cancel_handler != 0 &&
            g_signal_handler_is_connected(state->drag, state->cancel_handler))
            g_signal_handler_disconnect(state->drag, state->cancel_handler);
        if (state->drop_performed_handler != 0 &&
            g_signal_handler_is_connected(state->drag, state->drop_performed_handler))
            g_signal_handler_disconnect(state->drag, state->drop_performed_handler);
        if (state->dnd_finished_handler != 0 &&
            g_signal_handler_is_connected(state->drag, state->dnd_finished_handler))
            g_signal_handler_disconnect(state->drag, state->dnd_finished_handler);
        g_object_unref(state->drag);
    }
    if (state->page != NULL)
        g_object_unref(state->page);
    state->drag = NULL;
    state->page = NULL;
    state->cancel_handler = 0;
    state->drop_performed_handler = 0;
    state->dnd_finished_handler = 0;
    state->active = FALSE;
    state->left_root = FALSE;
    state->drop_performed = FALSE;
    state->dnd_finished = FALSE;
    state->native_handled = FALSE;
    state->page_changed = FALSE;
    state->pending = FALSE;
    state->claimed = FALSE;
    state->clear_deferred = FALSE;
}

static void
ultra_gtk_notebook_tear_out_free(UltraGTKNotebookTearOutState *state)
{
    ultra_gtk_notebook_tear_out_clear_drag(state);
    if (state->context_destroy != NULL)
        state->context_destroy(state->context);
    if (state->root != NULL)
        g_object_unref(state->root);
    if (state->notebook != NULL)
        g_object_unref(state->notebook);
    g_free(state);
}

static void
ultra_gtk_notebook_tear_out_finish_dispatch(UltraGTKNotebookTearOutState *state)
{
    g_assert(state->dispatch_depth > 0);
    state->dispatch_depth -= 1;
    if (state->closing && state->dispatch_depth == 0)
        ultra_gtk_notebook_tear_out_free(state);
}

static void
ultra_gtk_notebook_tear_out_finish_claim_dispatch(UltraGTKNotebookTearOutState *state)
{
    g_assert(state->claim_dispatch_active);
    state->claim_dispatch_active = FALSE;
    if (state->clear_deferred)
        ultra_gtk_notebook_tear_out_clear_drag(state);
    ultra_gtk_notebook_tear_out_finish_dispatch(state);
}

static void
ultra_gtk_notebook_tear_out_maybe_admit(
    UltraGTKNotebookTearOutState *state,
    GdkDrop *drop
);

static void
ultra_gtk_notebook_tear_out_drag_drop_performed(
    GdkDrag *drag,
    gpointer raw_state
)
{
    UltraGTKNotebookTearOutState *state = raw_state;
    if (!state->active || state->closing || drag != state->drag)
        return;
    state->drop_performed = TRUE;
}

static void
ultra_gtk_notebook_tear_out_drag_dnd_finished(
    GdkDrag *drag,
    gpointer raw_state
)
{
    UltraGTKNotebookTearOutState *state = raw_state;
    if (!state->active || state->closing || drag != state->drag)
        return;
    state->dnd_finished = TRUE;
    ultra_gtk_notebook_tear_out_clear_drag(state);
}

static void
ultra_gtk_notebook_tear_out_cancel_with_emitter(
    GdkDrag *drag,
    GdkDragCancelReason reason,
    UltraGTKNotebookTearOutState *state,
    GObject *emitter
)
{
    if (!state->active || state->closing || drag != state->drag)
        return;
    if (state->pending || (state->claimed && !state->native_handled)) {
        /* A repeated eligible cancellation cannot schedule another idle.
         * A different cancellation reason invalidates the pending/claimed route. */
        if (reason != GDK_DRAG_CANCEL_NO_TARGET && reason != GDK_DRAG_CANCEL_ERROR)
            ultra_gtk_notebook_tear_out_clear_drag(state);
        return;
    }
    if (!state->left_root || state->drop_performed || state->dnd_finished ||
        state->native_handled || state->page_changed ||
        (reason != GDK_DRAG_CANCEL_NO_TARGET && reason != GDK_DRAG_CANCEL_ERROR) ||
        gtk_notebook_page_num(state->notebook, state->page) < 0) {
        ultra_gtk_notebook_tear_out_clear_drag(state);
        return;
    }

    state->pending = TRUE;
    state->dispatch_depth += 1;
    /* The idle may be scheduled while this signal is emitted synchronously
     * outside GLib dispatch. Scope fences nested iteration in our callback;
     * the emitter guard survives into later handlers of this same emission. */
    ultra_gtk_native_scope_enter();
    if (emitter != NULL)
        ultra_gtk_native_idle_signal_enter(emitter);
    if (!state->closing && state->fallback_callback != NULL)
        state->fallback_callback(state->context, state->generation, state->page);
    ultra_gtk_notebook_tear_out_finish_dispatch(state);
    if (emitter != NULL)
        ultra_gtk_native_idle_signal_leave();
    ultra_gtk_native_scope_leave();
}

static void
ultra_gtk_notebook_tear_out_drag_cancel(
    GdkDrag *drag,
    GdkDragCancelReason reason,
    gpointer raw_state
)
{
    ultra_gtk_notebook_tear_out_cancel_with_emitter(
        drag, reason, raw_state, drag == NULL ? NULL : G_OBJECT(drag));
}

static void
ultra_gtk_notebook_tear_out_start(
    UltraGTKNotebookTearOutState *state,
    GtkWidget *page,
    GdkDrag *drag
)
{
    if (state->closing || state->active || page == NULL ||
        gtk_widget_get_root(GTK_WIDGET(state->notebook)) != (GtkRoot *)state->root ||
        gtk_notebook_page_num(state->notebook, page) < 0 ||
        !gtk_notebook_get_tab_detachable(state->notebook, page))
        return;

    state->active = TRUE;
    state->generation += 1;
    if (state->generation == 0)
        state->generation = 1;
    state->page = g_object_ref(page);
    if (drag != NULL) {
        state->drag = g_object_ref(drag);
        state->cancel_handler = g_signal_connect(
            drag, "cancel", G_CALLBACK(ultra_gtk_notebook_tear_out_drag_cancel), state);
        state->drop_performed_handler = g_signal_connect(
            drag, "drop-performed",
            G_CALLBACK(ultra_gtk_notebook_tear_out_drag_drop_performed), state);
        state->dnd_finished_handler = g_signal_connect(
            drag, "dnd-finished",
            G_CALLBACK(ultra_gtk_notebook_tear_out_drag_dnd_finished), state);
    }
}

static GtkWidget *
ultra_gtk_notebook_tear_out_page_from_drag(GdkDrag *drag)
{
    if (drag == NULL)
        return NULL;
    GdkContentProvider *provider = gdk_drag_get_content(drag);
    if (provider == NULL)
        return NULL;
    GdkContentFormats *formats = gdk_content_provider_ref_formats(provider);
    if (formats == NULL ||
        !gdk_content_formats_contain_gtype(formats, GTK_TYPE_NOTEBOOK_PAGE)) {
        if (formats != NULL)
            gdk_content_formats_unref(formats);
        return NULL;
    }
    gdk_content_formats_unref(formats);

    GValue value = G_VALUE_INIT;
    g_value_init(&value, GTK_TYPE_NOTEBOOK_PAGE);
    GError *error = NULL;
    gboolean obtained = gdk_content_provider_get_value(provider, &value, &error);
    if (error != NULL)
        g_error_free(error);
    GtkWidget *child = NULL;
    if (obtained) {
        GtkNotebookPage *notebook_page = g_value_get_object(&value);
        if (notebook_page != NULL)
            child = gtk_notebook_page_get_child(notebook_page);
    }
    g_value_unset(&value);
    return child;
}

static void
ultra_gtk_notebook_tear_out_maybe_admit(
    UltraGTKNotebookTearOutState *state,
    GdkDrop *drop
)
{
    if (state->closing || state->active || drop == NULL)
        return;
    GdkDrag *drag = gdk_drop_get_drag(drop);
    GtkWidget *page = ultra_gtk_notebook_tear_out_page_from_drag(drag);
    if (page != NULL)
        ultra_gtk_notebook_tear_out_start(state, page, drag);
}

static void
ultra_gtk_notebook_tear_out_enter(
    GtkDropControllerMotion *controller,
    double x,
    double y,
    gpointer raw_state
)
{
    (void)x;
    (void)y;
    UltraGTKNotebookTearOutState *state = raw_state;
    ultra_gtk_notebook_tear_out_maybe_admit(
        state, gtk_drop_controller_motion_get_drop(controller));
}

static void
ultra_gtk_notebook_tear_out_motion(
    GtkDropControllerMotion *controller,
    double x,
    double y,
    gpointer raw_state
)
{
    (void)x;
    (void)y;
    UltraGTKNotebookTearOutState *state = raw_state;
    ultra_gtk_notebook_tear_out_maybe_admit(
        state, gtk_drop_controller_motion_get_drop(controller));
}

static void
ultra_gtk_notebook_tear_out_leave(
    GtkDropControllerMotion *controller,
    gpointer raw_state
)
{
    (void)controller;
    UltraGTKNotebookTearOutState *state = raw_state;
    if (state->active && !state->closing)
        state->left_root = TRUE;
}

static void
ultra_gtk_notebook_tear_out_page_event(
    GtkNotebook *notebook,
    GtkWidget *child,
    guint page_num,
    gpointer raw_state
)
{
    (void)notebook;
    (void)page_num;
    UltraGTKNotebookTearOutState *state = raw_state;
    if (state->active && !state->closing && child == state->page)
        state->page_changed = TRUE;
}

static GtkNotebook *
ultra_gtk_notebook_tear_out_create_window(
    GtkNotebook *notebook,
    GtkWidget *page,
    gpointer raw_state
)
{
    UltraGTKNotebookTearOutState *state = raw_state;
    if (state->closing || state->create_callback == NULL)
        return NULL;
    const gboolean exact_active_generation = state->active && state->page == page;
    if (exact_active_generation) {
        if (state->claimed)
            return NULL;
        state->claimed = TRUE;
        state->native_handled = TRUE;
        state->claim_dispatch_active = TRUE;
        /* If cancel already queued an idle, the native route resolves that
         * terminal generation. The now-stale idle must not consume a successor. */
        if (state->pending)
            state->clear_deferred = TRUE;
        state->pending = FALSE;
    }
    state->dispatch_depth += 1;
    ultra_gtk_native_scope_enter();
    ultra_gtk_native_idle_signal_enter(G_OBJECT(notebook));
    GtkNotebook *destination = NULL;
    if (!state->closing)
        destination = state->create_callback(state->context, page);
    if (exact_active_generation)
        ultra_gtk_notebook_tear_out_finish_claim_dispatch(state);
    else
        ultra_gtk_notebook_tear_out_finish_dispatch(state);
    /* Dispatch release can destroy state. Only thread-local fences remain. */
    ultra_gtk_native_idle_signal_leave();
    ultra_gtk_native_scope_leave();
    return destination;
}

UltraGTKNotebookTearOutState *
ultra_gtk_notebook_tear_out_connect(
    GtkNotebook *notebook,
    UltraGTKNotebookTearOutCreateCallback create_callback,
    UltraGTKNotebookTearOutFallbackCallback fallback_callback,
    gpointer context,
    UltraGTKNotebookSignalContextDestroy context_destroy
)
{
    GtkRoot *root = notebook == NULL ? NULL : gtk_widget_get_root(GTK_WIDGET(notebook));
    if (notebook == NULL || !GTK_IS_WINDOW(root) || create_callback == NULL ||
        fallback_callback == NULL) {
        if (context_destroy != NULL)
            context_destroy(context);
        return NULL;
    }

    UltraGTKNotebookTearOutState *state = g_new0(UltraGTKNotebookTearOutState, 1);
    state->notebook = g_object_ref(notebook);
    state->root = g_object_ref(GTK_WIDGET(root));
    state->create_callback = create_callback;
    state->fallback_callback = fallback_callback;
    state->context_destroy = context_destroy;
    state->context = context;
    state->motion = GTK_DROP_CONTROLLER_MOTION(gtk_drop_controller_motion_new());
    g_object_ref(state->motion);
    state->enter_handler = g_signal_connect(
        state->motion, "enter", G_CALLBACK(ultra_gtk_notebook_tear_out_enter), state);
    state->motion_handler = g_signal_connect(
        state->motion, "motion", G_CALLBACK(ultra_gtk_notebook_tear_out_motion), state);
    state->leave_handler = g_signal_connect(
        state->motion, "leave", G_CALLBACK(ultra_gtk_notebook_tear_out_leave), state);
    gtk_widget_add_controller(state->root, GTK_EVENT_CONTROLLER(state->motion));
    state->create_handler = g_signal_connect(
        notebook, "create-window",
        G_CALLBACK(ultra_gtk_notebook_tear_out_create_window), state);
    state->page_added_handler = g_signal_connect(
        notebook, "page-added", G_CALLBACK(ultra_gtk_notebook_tear_out_page_event), state);
    state->page_removed_handler = g_signal_connect(
        notebook, "page-removed", G_CALLBACK(ultra_gtk_notebook_tear_out_page_event), state);
    if (state->create_handler == 0 || state->page_added_handler == 0 ||
        state->page_removed_handler == 0) {
        ultra_gtk_notebook_tear_out_disconnect(state);
        return NULL;
    }
    return state;
}

void
ultra_gtk_notebook_tear_out_disconnect(UltraGTKNotebookTearOutState *state)
{
    if (state == NULL || state->closing)
        return;
    state->closing = TRUE;
    state->pending = FALSE;
    if (state->notebook != NULL) {
        if (state->create_handler != 0 && g_signal_handler_is_connected(state->notebook, state->create_handler))
            g_signal_handler_disconnect(state->notebook, state->create_handler);
        if (state->page_added_handler != 0 && g_signal_handler_is_connected(state->notebook, state->page_added_handler))
            g_signal_handler_disconnect(state->notebook, state->page_added_handler);
        if (state->page_removed_handler != 0 && g_signal_handler_is_connected(state->notebook, state->page_removed_handler))
            g_signal_handler_disconnect(state->notebook, state->page_removed_handler);
    }
    if (state->motion != NULL) {
        if (state->enter_handler != 0 && g_signal_handler_is_connected(state->motion, state->enter_handler))
            g_signal_handler_disconnect(state->motion, state->enter_handler);
        if (state->motion_handler != 0 && g_signal_handler_is_connected(state->motion, state->motion_handler))
            g_signal_handler_disconnect(state->motion, state->motion_handler);
        if (state->leave_handler != 0 && g_signal_handler_is_connected(state->motion, state->leave_handler))
            g_signal_handler_disconnect(state->motion, state->leave_handler);
        if (state->root != NULL && gtk_event_controller_get_widget(GTK_EVENT_CONTROLLER(state->motion)) != NULL)
            gtk_widget_remove_controller(state->root, GTK_EVENT_CONTROLLER(state->motion));
        g_object_unref(state->motion);
        state->motion = NULL;
    }
    if (state->dispatch_depth == 0)
        ultra_gtk_notebook_tear_out_free(state);
}

static gboolean
ultra_gtk_notebook_tear_out_fallback_inputs_valid(
    UltraGTKNotebookTearOutState *state,
    GtkWidget *page
)
{
    return state->page == page && page != NULL && state->left_root &&
        !state->drop_performed && !state->dnd_finished && !state->native_handled &&
        !state->page_changed && !state->clear_deferred &&
        gtk_widget_get_root(GTK_WIDGET(state->notebook)) == (GtkRoot *)state->root &&
        gtk_notebook_page_num(state->notebook, page) >= 0 &&
        gtk_notebook_get_tab_detachable(state->notebook, page);
}

gboolean
ultra_gtk_notebook_tear_out_claim_fallback(
    UltraGTKNotebookTearOutState *state,
    guint64 generation,
    GtkWidget *page
)
{
    if (state == NULL || state->closing || !state->active || !state->pending ||
        state->generation != generation)
        return FALSE;
    if (state->claimed || !ultra_gtk_notebook_tear_out_fallback_inputs_valid(state, page)) {
        ultra_gtk_notebook_tear_out_clear_drag(state);
        return FALSE;
    }
    state->claimed = TRUE;
    state->pending = FALSE;
    state->claim_dispatch_active = TRUE;
    state->dispatch_depth += 1;
    return TRUE;
}

gboolean
ultra_gtk_notebook_tear_out_validate_claimed_fallback(
    UltraGTKNotebookTearOutState *state,
    guint64 generation,
    GtkWidget *page
)
{
    return state != NULL && !state->closing && state->active &&
        state->generation == generation && state->claimed &&
        state->claim_dispatch_active &&
        ultra_gtk_notebook_tear_out_fallback_inputs_valid(state, page);
}

void
ultra_gtk_notebook_tear_out_resolve(
    UltraGTKNotebookTearOutState *state,
    guint64 generation
)
{
    if (state != NULL && state->active && state->generation == generation)
        ultra_gtk_notebook_tear_out_clear_drag(state);
}

void
ultra_gtk_notebook_tear_out_release_dispatch(UltraGTKNotebookTearOutState *state)
{
    if (state != NULL)
        ultra_gtk_notebook_tear_out_finish_claim_dispatch(state);
}

gboolean
ultra_gtk_notebook_tear_out_move_page(
    GtkNotebook *source,
    GtkNotebook *destination,
    GtkWidget *page
)
{
    if (source == NULL || destination == NULL || source == destination || page == NULL ||
        gtk_notebook_page_num(source, page) < 0)
        return FALSE;
    g_object_ref(source);
    g_object_ref(destination);
    GtkWidget *label = gtk_notebook_get_tab_label(source, page);
    if (label != NULL)
        g_object_ref(label);
    gboolean reorderable = gtk_notebook_get_tab_reorderable(source, page);
    gboolean detachable = gtk_notebook_get_tab_detachable(source, page);
    g_object_ref(page);
    gtk_notebook_detach_tab(source, page);
    if (gtk_widget_get_parent(page) != NULL) {
        if (label != NULL)
            g_object_unref(label);
        g_object_unref(page);
        g_object_unref(destination);
        g_object_unref(source);
        return FALSE;
    }
    gint index = gtk_notebook_append_page(destination, page, label);
    if (index >= 0 && gtk_notebook_page_num(destination, page) >= 0)
        gtk_notebook_set_tab_reorderable(destination, page, reorderable);
    if (index >= 0 && gtk_notebook_page_num(destination, page) >= 0)
        gtk_notebook_set_tab_detachable(destination, page, detachable);
    index = gtk_notebook_page_num(destination, page);
    if (index >= 0)
        gtk_notebook_set_current_page(destination, index);
    index = gtk_notebook_page_num(destination, page);
    if (label != NULL)
        g_object_unref(label);
    g_object_unref(page);
    g_object_unref(destination);
    g_object_unref(source);
    return index >= 0;
}

gboolean
ultra_gtk_notebook_tear_out_test_begin(
    UltraGTKNotebookTearOutState *state,
    GtkWidget *page
)
{
    if (state == NULL || state->closing || state->active || page == NULL ||
        gtk_notebook_page_num(state->notebook, page) < 0 ||
        !gtk_notebook_get_tab_detachable(state->notebook, page))
        return FALSE;
    ultra_gtk_notebook_tear_out_start(state, page, NULL);
    return state->active;
}

void ultra_gtk_notebook_tear_out_test_leave(UltraGTKNotebookTearOutState *state) {
    if (state != NULL && state->active && !state->closing) state->left_root = TRUE;
}
void ultra_gtk_notebook_tear_out_test_drop_performed(UltraGTKNotebookTearOutState *state) {
    if (state != NULL) ultra_gtk_notebook_tear_out_drag_drop_performed(NULL, state);
}
void ultra_gtk_notebook_tear_out_test_dnd_finished(UltraGTKNotebookTearOutState *state) {
    if (state != NULL) ultra_gtk_notebook_tear_out_drag_dnd_finished(NULL, state);
}
void ultra_gtk_notebook_tear_out_test_cancel(UltraGTKNotebookTearOutState *state, GdkDragCancelReason reason) {
    if (state != NULL) ultra_gtk_notebook_tear_out_drag_cancel(NULL, reason, state);
}
void ultra_gtk_notebook_tear_out_test_native_handled(UltraGTKNotebookTearOutState *state, GtkWidget *page) {
    if (state != NULL && state->active && state->page == page) state->native_handled = TRUE;
}

/* F03 deterministic signal-tail probes. These do not manufacture a GdkDrag
 * or issue a desktop gesture. The cancel seam uses the same transition and
 * fence as the actual GdkDrag handler with a real synchronous GObject emitter. */
static void
ultra_gtk_notebook_tear_out_test_late_probe(
    GObject *emitter,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
)
{
    const guint before = ultra_gtk_native_idle_test_raw_nested_marker_dispatch_count();
    ultra_gtk_native_idle_test_schedule_raw_nested_marker();
    for (guint turn = 0; turn < 32; turn++)
        (void)g_main_context_iteration(g_main_context_default(), FALSE);
    observer(
        context,
        ultra_gtk_native_idle_test_raw_nested_marker_dispatch_count() > before,
        g_main_depth(),
        g_signal_get_invocation_hint(emitter) != NULL,
        ultra_gtk_native_idle_test_scope_depth()
    );
}

static GtkNotebook *
ultra_gtk_notebook_tear_out_test_late_create_window(
    GtkNotebook *notebook,
    GtkWidget *page,
    gpointer user_data
)
{
    (void)page;
    UltraGTKNotebookLateSignalContext *context = user_data;
    ultra_gtk_notebook_tear_out_test_late_probe(
        G_OBJECT(notebook), context->observer, context->context);
    return NULL;
}

gulong
ultra_gtk_notebook_tear_out_test_connect_late_create_window(
    GtkNotebook *notebook,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
)
{
    UltraGTKNotebookLateSignalContext *closure_context =
        g_new0(UltraGTKNotebookLateSignalContext, 1);
    closure_context->observer = observer;
    closure_context->context = context;
    return g_signal_connect_data(
        notebook, "create-window",
        G_CALLBACK(ultra_gtk_notebook_tear_out_test_late_create_window),
        closure_context, ultra_gtk_notebook_test_late_signal_context_destroy, 0);
}

typedef struct UltraGTKNotebookTearOutTestCancelSignal {
    UltraGTKNotebookTearOutState *state;
    GdkDragCancelReason reason;
    UltraGTKNotebookIdleTestObserver observer;
    gpointer context;
} UltraGTKNotebookTearOutTestCancelSignal;

static void
ultra_gtk_notebook_tear_out_test_cancel_signal(
    GObject *emitter,
    GParamSpec *property,
    gpointer user_data
)
{
    (void)property;
    UltraGTKNotebookTearOutTestCancelSignal *probe = user_data;
    ultra_gtk_notebook_tear_out_cancel_with_emitter(
        NULL, probe->reason, probe->state, emitter);
}

static void
ultra_gtk_notebook_tear_out_test_cancel_late_signal(
    GObject *emitter,
    GParamSpec *property,
    gpointer user_data
)
{
    (void)property;
    UltraGTKNotebookTearOutTestCancelSignal *probe = user_data;
    ultra_gtk_notebook_tear_out_test_late_probe(
        emitter, probe->observer, probe->context);
}

gboolean
ultra_gtk_notebook_tear_out_test_cancel_in_signal(
    UltraGTKNotebookTearOutState *state,
    GdkDragCancelReason reason,
    UltraGTKNotebookIdleTestObserver observer,
    gpointer context
)
{
    /* The existing deterministic begin seam owns no native drag. Never
     * replace a real drag emitter or bypass actual drag identity admission. */
    if (state == NULL || !state->active || state->closing ||
        state->drag != NULL || observer == NULL)
        return FALSE;
    GSimpleAction *action = g_simple_action_new("tear-out-cancel-probe", NULL);
    UltraGTKNotebookTearOutTestCancelSignal probe = {
        .state = state, .reason = reason, .observer = observer, .context = context
    };
    g_signal_connect(action, "notify::enabled",
        G_CALLBACK(ultra_gtk_notebook_tear_out_test_cancel_signal), &probe);
    g_signal_connect(action, "notify::enabled",
        G_CALLBACK(ultra_gtk_notebook_tear_out_test_cancel_late_signal), &probe);
    /* A real synchronous native emission, outside a GSource dispatch. */
    g_simple_action_set_enabled(action, FALSE);
    g_object_unref(action);
    return TRUE;
}
