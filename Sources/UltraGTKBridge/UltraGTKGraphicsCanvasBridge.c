#include "UltraGTKBridge.h"
#include <dlfcn.h>

typedef struct UltraGTKGraphicsCanvasCallbackState {
    gint references;
    gboolean active;
    UltraGTKGraphicsCanvasCallback callback;
    gpointer context;
    GDestroyNotify context_destroy;
} UltraGTKGraphicsCanvasCallbackState;

typedef struct _UltraGTKGraphicsCanvas {
    GtkWidget parent_instance;
    int natural_width;
    int natural_height;
    GskRenderNode *render_node;
    UltraGTKGraphicsCanvasCallbackState *callback_state;
} UltraGTKGraphicsCanvas;

typedef struct _UltraGTKGraphicsCanvasClass {
    GtkWidgetClass parent_class;
} UltraGTKGraphicsCanvasClass;

G_DEFINE_TYPE(UltraGTKGraphicsCanvas, ultra_gtk_graphics_canvas, GTK_TYPE_WIDGET)

static UltraGTKGraphicsCanvasCallbackState *callback_state_ref(
    UltraGTKGraphicsCanvasCallbackState *state
) {
    if (state != NULL) {
        g_atomic_int_inc(&state->references);
    }
    return state;
}

static void callback_state_unref(UltraGTKGraphicsCanvasCallbackState *state) {
    if (state == NULL || !g_atomic_int_dec_and_test(&state->references)) {
        return;
    }
    if (state->context_destroy != NULL) {
        state->context_destroy(state->context);
    }
    g_free(state);
}

static void clear_callback_state(UltraGTKGraphicsCanvas *canvas) {
    UltraGTKGraphicsCanvasCallbackState *state = canvas->callback_state;
    canvas->callback_state = NULL;
    if (state != NULL) {
        state->active = FALSE;
        callback_state_unref(state);
    }
}

static void emit_canvas_event(
    UltraGTKGraphicsCanvas *canvas,
    UltraGTKGraphicsCanvasEvent event,
    int width,
    int height
) {
    UltraGTKGraphicsCanvasCallbackState *state = callback_state_ref(canvas->callback_state);
    if (state == NULL) {
        return;
    }
    if (state->active && state->callback != NULL) {
        state->callback(
            GTK_WIDGET(canvas),
            (int)event,
            width,
            height,
            gtk_widget_get_scale_factor(GTK_WIDGET(canvas)),
            gtk_widget_get_mapped(GTK_WIDGET(canvas)) != 0,
            state->context
        );
    }
    callback_state_unref(state);
}

static void graphics_canvas_measure(
    GtkWidget *widget,
    GtkOrientation orientation,
    int for_size,
    int *minimum,
    int *natural,
    int *minimum_baseline,
    int *natural_baseline
) {
    (void)for_size;
    UltraGTKGraphicsCanvas *canvas = (UltraGTKGraphicsCanvas *)widget;
    *minimum = 0;
    *natural = orientation == GTK_ORIENTATION_HORIZONTAL
        ? canvas->natural_width
        : canvas->natural_height;
    if (minimum_baseline != NULL) {
        *minimum_baseline = -1;
    }
    if (natural_baseline != NULL) {
        *natural_baseline = -1;
    }
}

static void graphics_canvas_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    UltraGTKGraphicsCanvas *canvas = (UltraGTKGraphicsCanvas *)widget;
    if (canvas->render_node != NULL) {
        gtk_snapshot_append_node(snapshot, canvas->render_node);
    }
}

static void graphics_canvas_map(GtkWidget *widget) {
    GTK_WIDGET_CLASS(ultra_gtk_graphics_canvas_parent_class)->map(widget);
    emit_canvas_event(
        (UltraGTKGraphicsCanvas *)widget,
        ULTRA_GTK_GRAPHICS_CANVAS_MAPPED,
        gtk_widget_get_width(widget),
        gtk_widget_get_height(widget)
    );
}

static void graphics_canvas_unmap(GtkWidget *widget) {
    GTK_WIDGET_CLASS(ultra_gtk_graphics_canvas_parent_class)->unmap(widget);
    emit_canvas_event(
        (UltraGTKGraphicsCanvas *)widget,
        ULTRA_GTK_GRAPHICS_CANVAS_UNMAPPED,
        gtk_widget_get_width(widget),
        gtk_widget_get_height(widget)
    );
}

static void graphics_canvas_size_allocate(
    GtkWidget *widget,
    int width,
    int height,
    int baseline
) {
    GTK_WIDGET_CLASS(ultra_gtk_graphics_canvas_parent_class)->size_allocate(
        widget,
        width,
        height,
        baseline
    );
    emit_canvas_event(
        (UltraGTKGraphicsCanvas *)widget,
        ULTRA_GTK_GRAPHICS_CANVAS_ALLOCATED,
        width,
        height
    );
}

static void graphics_canvas_scale_changed(GObject *object, GParamSpec *property, gpointer context) {
    (void)property;
    (void)context;
    GtkWidget *widget = GTK_WIDGET(object);
    emit_canvas_event(
        (UltraGTKGraphicsCanvas *)widget,
        ULTRA_GTK_GRAPHICS_CANVAS_SCALE_CHANGED,
        gtk_widget_get_width(widget),
        gtk_widget_get_height(widget)
    );
}

static void graphics_canvas_dispose(GObject *object) {
    UltraGTKGraphicsCanvas *canvas = (UltraGTKGraphicsCanvas *)object;
    emit_canvas_event(
        canvas,
        ULTRA_GTK_GRAPHICS_CANVAS_DISPOSED,
        gtk_widget_get_width(GTK_WIDGET(canvas)),
        gtk_widget_get_height(GTK_WIDGET(canvas))
    );
    clear_callback_state(canvas);
    if (canvas->render_node != NULL) {
        gsk_render_node_unref(canvas->render_node);
        canvas->render_node = NULL;
    }
    G_OBJECT_CLASS(ultra_gtk_graphics_canvas_parent_class)->dispose(object);
}

static void ultra_gtk_graphics_canvas_class_init(UltraGTKGraphicsCanvasClass *class) {
    GtkWidgetClass *widget_class = GTK_WIDGET_CLASS(class);
    GObjectClass *object_class = G_OBJECT_CLASS(class);
    widget_class->measure = graphics_canvas_measure;
    widget_class->snapshot = graphics_canvas_snapshot;
    widget_class->map = graphics_canvas_map;
    widget_class->unmap = graphics_canvas_unmap;
    widget_class->size_allocate = graphics_canvas_size_allocate;
    object_class->dispose = graphics_canvas_dispose;
}

static void ultra_gtk_graphics_canvas_init(UltraGTKGraphicsCanvas *canvas) {
    canvas->natural_width = 1;
    canvas->natural_height = 1;
    canvas->render_node = NULL;
    canvas->callback_state = NULL;
    gtk_widget_set_focusable(GTK_WIDGET(canvas), FALSE);
    g_signal_connect(
        canvas,
        "notify::scale-factor",
        G_CALLBACK(graphics_canvas_scale_changed),
        NULL
    );
}

GtkWidget *ultra_gtk_graphics_canvas_new(int natural_width, int natural_height) {
    if (natural_width <= 0 || natural_height <= 0) {
        return NULL;
    }
    UltraGTKGraphicsCanvas *canvas = g_object_new(
        ultra_gtk_graphics_canvas_get_type(),
        NULL
    );
    if (canvas == NULL) {
        return NULL;
    }
    canvas->natural_width = natural_width;
    canvas->natural_height = natural_height;
    return GTK_WIDGET(canvas);
}

gboolean ultra_gtk_is_graphics_canvas(GtkWidget *widget) {
    return widget != NULL && G_TYPE_CHECK_INSTANCE_TYPE(
        widget,
        ultra_gtk_graphics_canvas_get_type()
    );
}

gboolean ultra_gtk_graphics_canvas_set_callback(
    GtkWidget *widget,
    UltraGTKGraphicsCanvasCallback callback,
    gpointer context,
    GDestroyNotify context_destroy
) {
    if (!ultra_gtk_is_graphics_canvas(widget) || callback == NULL) {
        return FALSE;
    }
    UltraGTKGraphicsCanvas *canvas = (UltraGTKGraphicsCanvas *)widget;
    clear_callback_state(canvas);
    UltraGTKGraphicsCanvasCallbackState *state = g_new0(
        UltraGTKGraphicsCanvasCallbackState,
        1
    );
    if (state == NULL) {
        return FALSE;
    }
    state->references = 1;
    state->active = TRUE;
    state->callback = callback;
    state->context = context;
    state->context_destroy = context_destroy;
    canvas->callback_state = state;
    return TRUE;
}

void ultra_gtk_graphics_canvas_clear_callback(GtkWidget *widget) {
    if (ultra_gtk_is_graphics_canvas(widget)) {
        clear_callback_state((UltraGTKGraphicsCanvas *)widget);
    }
}

gboolean ultra_gtk_graphics_canvas_replace_render_node(
    GtkWidget *widget,
    GskRenderNode *borrowed_node
) {
    if (!ultra_gtk_is_graphics_canvas(widget)) {
        return FALSE;
    }
    GskRenderNode *replacement = borrowed_node == NULL
        ? NULL
        : gsk_render_node_ref(borrowed_node);
    UltraGTKGraphicsCanvas *canvas = (UltraGTKGraphicsCanvas *)widget;
    GskRenderNode *previous = canvas->render_node;
    canvas->render_node = replacement;
    if (previous != NULL) {
        gsk_render_node_unref(previous);
    }
    gtk_widget_queue_draw(widget);
    return TRUE;
}

GskRenderNode *ultra_gtk_graphics_canvas_get_render_node(GtkWidget *widget) {
    if (!ultra_gtk_is_graphics_canvas(widget)) {
        return NULL;
    }
    return ((UltraGTKGraphicsCanvas *)widget)->render_node;
}

typedef struct UltraGTKGraphicsFrameCallbackState {
    UltraGTKGraphicsFrameCallback callback;
    gpointer context;
    GDestroyNotify context_destroy;
} UltraGTKGraphicsFrameCallbackState;

static gboolean graphics_frame_callback(
    GtkWidget *widget,
    GdkFrameClock *frame_clock,
    gpointer context
) {
    (void)frame_clock;
    UltraGTKGraphicsFrameCallbackState *state = context;
    return state->callback(widget, state->context);
}

static void graphics_frame_context_destroy(gpointer context) {
    UltraGTKGraphicsFrameCallbackState *state = context;
    if (state->context_destroy != NULL) {
        state->context_destroy(state->context);
    }
    g_free(state);
}

guint ultra_gtk_graphics_canvas_add_tick_callback(
    GtkWidget *widget,
    UltraGTKGraphicsFrameCallback callback,
    gpointer context,
    GDestroyNotify context_destroy
) {
    if (!ultra_gtk_is_graphics_canvas(widget) || callback == NULL ||
        gtk_widget_get_mapped(widget) == 0) {
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        return 0;
    }
    UltraGTKGraphicsFrameCallbackState *state = g_new0(
        UltraGTKGraphicsFrameCallbackState,
        1
    );
    if (state == NULL) {
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        return 0;
    }
    state->callback = callback;
    state->context = context;
    state->context_destroy = context_destroy;
    guint identifier = gtk_widget_add_tick_callback(
        widget,
        graphics_frame_callback,
        state,
        graphics_frame_context_destroy
    );
    if (identifier == 0) {
        graphics_frame_context_destroy(state);
    }
    return identifier;
}

void ultra_gtk_graphics_canvas_remove_tick_callback(GtkWidget *widget, guint identifier) {
    if (ultra_gtk_is_graphics_canvas(widget) && identifier != 0) {
        gtk_widget_remove_tick_callback(widget, identifier);
    }
}

static gboolean graphics_runtime_has_mask_node(void) {
#if GTK_CHECK_VERSION(4, 10, 0)
    return gtk_get_major_version() > 4 ||
        (gtk_get_major_version() == 4 && gtk_get_minor_version() >= 10);
#else
    return FALSE;
#endif
}

gboolean ultra_gtk_graphics_mask_node_supported(void) {
#if GTK_CHECK_VERSION(4, 10, 0)
    if (!graphics_runtime_has_mask_node()) {
        return FALSE;
    }
    return dlsym(RTLD_DEFAULT, "gsk_mask_node_new") != NULL;
#else
    return FALSE;
#endif
}

GskRenderNode *ultra_gtk_graphics_mask_node_new(
    GskRenderNode *source,
    GskRenderNode *mask
) {
#if GTK_CHECK_VERSION(4, 10, 0)
    if (source == NULL || mask == NULL || !ultra_gtk_graphics_mask_node_supported()) {
        return NULL;
    }
    typedef GskRenderNode *(*MaskNodeNew)(GskRenderNode *, GskRenderNode *, GskMaskMode);
    MaskNodeNew mask_node_new = (MaskNodeNew)dlsym(RTLD_DEFAULT, "gsk_mask_node_new");
    return mask_node_new(source, mask, GSK_MASK_MODE_ALPHA);
#else
    (void)source;
    (void)mask;
    return NULL;
#endif
}
