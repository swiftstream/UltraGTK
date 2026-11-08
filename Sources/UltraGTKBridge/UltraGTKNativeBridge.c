#include "UltraGTKBridge.h"
#include <math.h>

GtkWidget *ultra_gtk_widget_new_box(void) { return gtk_box_new(GTK_ORIENTATION_VERTICAL, 0); }
GtkWidget *ultra_gtk_constraint_view_new(void) {
    GtkWidget *widget = gtk_fixed_new();
    if (widget == NULL) {
        return NULL;
    }

    GtkLayoutManager *layout = gtk_constraint_layout_new();
    if (layout == NULL) {
        g_object_unref(widget);
        return NULL;
    }

    gtk_widget_set_layout_manager(widget, layout);
    return widget;
}
GtkWidget *ultra_gtk_widget_ref_sink(GtkWidget *widget) { return GTK_WIDGET(g_object_ref_sink(widget)); }
GtkWidget *ultra_gtk_widget_ref(GtkWidget *widget) { return GTK_WIDGET(g_object_ref(widget)); }
void ultra_gtk_widget_unref(GtkWidget *widget) { g_object_unref(widget); }
gboolean ultra_gtk_is_constraint_view(GtkWidget *widget) {
    return widget != NULL && GTK_IS_CONSTRAINT_LAYOUT(gtk_widget_get_layout_manager(widget));
}

static void ultra_gtk_constraint_prime_measure_postorder(GtkWidget *widget) {
    if (widget == NULL) {
        return;
    }

    for (GtkWidget *child = gtk_widget_get_first_child(widget);
         child != NULL;
         child = gtk_widget_get_next_sibling(child)) {
        ultra_gtk_constraint_prime_measure_postorder(child);
    }

    if (!ultra_gtk_is_constraint_view(widget)) {
        return;
    }

    int minimum = 0;
    int natural = 0;
    gtk_widget_measure(widget, GTK_ORIENTATION_HORIZONTAL, -1, &minimum, &natural, NULL, NULL);
    gtk_widget_measure(widget, GTK_ORIENTATION_VERTICAL, -1, &minimum, &natural, NULL, NULL);
}

void ultra_gtk_object_weak_ref(GObject *object, UltraGTKWeakNotify notify, gpointer data) { g_object_weak_ref(object, notify, data); }
void ultra_gtk_box_append(GtkWidget *box, GtkWidget *child) { gtk_box_append(GTK_BOX(box), child); }
void ultra_gtk_box_remove(GtkWidget *box, GtkWidget *child) { gtk_box_remove(GTK_BOX(box), child); }
gboolean ultra_gtk_constraint_view_add_child(GtkWidget *parent, GtkWidget *child) {
    if (!ultra_gtk_is_constraint_view(parent) || child == NULL || !GTK_IS_WIDGET(child) || parent == child) {
        return FALSE;
    }
    if (gtk_widget_get_parent(child) != NULL) {
        return FALSE;
    }

    gtk_widget_set_parent(child, parent);
    if (gtk_widget_get_parent(child) != parent) {
        return FALSE;
    }
    if (gtk_widget_get_root(parent) != NULL) {
        ultra_gtk_constraint_prime_measure_postorder(parent);
    }
    return TRUE;
}

gboolean ultra_gtk_constraint_view_remove_child(GtkWidget *parent, GtkWidget *child) {
    if (!ultra_gtk_is_constraint_view(parent) || child == NULL || !GTK_IS_WIDGET(child)) {
        return FALSE;
    }
    if (gtk_widget_get_parent(child) != parent) {
        return FALSE;
    }

    gtk_widget_unparent(child);
    if (gtk_widget_get_parent(child) != NULL) {
        return FALSE;
    }
    if (gtk_widget_get_root(parent) != NULL) {
        ultra_gtk_constraint_prime_measure_postorder(parent);
    }
    return TRUE;
}

static gboolean ultra_gtk_constraint_view_contains(GtkWidget *parent, GtkWidget *widget) {
    return ultra_gtk_is_constraint_view(parent) && widget != NULL && GTK_IS_WIDGET(widget) &&
        (widget == parent || gtk_widget_get_parent(widget) == parent);
}

gboolean ultra_gtk_constraint_project_attribute(
    GtkWidget *widget,
    int attribute,
    int *native_attribute,
    double *offset
) {
    if (widget == NULL || !GTK_IS_WIDGET(widget) || native_attribute == NULL || offset == NULL) {
        return FALSE;
    }

    *offset = 0.0;
    switch (attribute) {
        case 0:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_NONE;
            return TRUE;
        case 1:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_LEFT;
            return TRUE;
        case 2:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_RIGHT;
            return TRUE;
        case 3:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_TOP;
            return TRUE;
        case 4:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_BOTTOM;
            return TRUE;
        case 5:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_START;
            return TRUE;
        case 6:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_END;
            return TRUE;
        case 7:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_WIDTH;
            return TRUE;
        case 8:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_HEIGHT;
            return TRUE;
        case 9:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_CENTER_X;
            return TRUE;
        case 10:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_CENTER_Y;
            return TRUE;
        case 11:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_TOP;
            *offset = (double)gtk_widget_get_margin_top(widget);
            return TRUE;
        case 12:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_BOTTOM;
            *offset = -(double)gtk_widget_get_margin_bottom(widget);
            return TRUE;
        case 13:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_START;
            *offset = (double)gtk_widget_get_margin_start(widget);
            return TRUE;
        case 14:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_END;
            *offset = -(double)gtk_widget_get_margin_end(widget);
            return TRUE;
        case 15: {
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_LEFT;
            const gboolean rtl = gtk_widget_get_direction(widget) == GTK_TEXT_DIR_RTL;
            *offset = (double)(rtl ? gtk_widget_get_margin_end(widget) : gtk_widget_get_margin_start(widget));
            return TRUE;
        }
        case 16: {
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_RIGHT;
            const gboolean rtl = gtk_widget_get_direction(widget) == GTK_TEXT_DIR_RTL;
            *offset = -(double)(rtl ? gtk_widget_get_margin_start(widget) : gtk_widget_get_margin_end(widget));
            return TRUE;
        }
        case 17: {
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_CENTER_X;
            const gboolean rtl = gtk_widget_get_direction(widget) == GTK_TEXT_DIR_RTL;
            const double left = (double)(rtl ? gtk_widget_get_margin_end(widget) : gtk_widget_get_margin_start(widget));
            const double right = (double)(rtl ? gtk_widget_get_margin_start(widget) : gtk_widget_get_margin_end(widget));
            *offset = (left - right) / 2.0;
            return TRUE;
        }
        case 18:
            *native_attribute = GTK_CONSTRAINT_ATTRIBUTE_CENTER_Y;
            *offset = ((double)gtk_widget_get_margin_top(widget) - (double)gtk_widget_get_margin_bottom(widget)) / 2.0;
            return TRUE;
        default:
            return FALSE;
    }
}

static GtkConstraint *ultra_gtk_constraint_new_detached(
    GtkWidget *parent,
    GtkWidget *target,
    int target_attribute,
    int relation,
    GtkWidget *source,
    int source_attribute,
    double multiplier,
    double constant,
    int strength
) {
    if (!ultra_gtk_is_constraint_view(parent) || !isfinite(multiplier) || !isfinite(constant) || strength <= 0) {
        return NULL;
    }
    if ((target != NULL && !ultra_gtk_constraint_view_contains(parent, target)) ||
        (source != NULL && !ultra_gtk_constraint_view_contains(parent, source))) {
        return NULL;
    }
    if (target_attribute <= GTK_CONSTRAINT_ATTRIBUTE_NONE || target_attribute > GTK_CONSTRAINT_ATTRIBUTE_CENTER_Y ||
        relation < GTK_CONSTRAINT_RELATION_LE || relation > GTK_CONSTRAINT_RELATION_GE) {
        return NULL;
    }
    if (source == NULL && source_attribute != GTK_CONSTRAINT_ATTRIBUTE_NONE) {
        return NULL;
    }
    if (source != NULL && source_attribute <= GTK_CONSTRAINT_ATTRIBUTE_NONE) {
        return NULL;
    }

    if (source == NULL) {
        return gtk_constraint_new_constant(
            target,
            (GtkConstraintAttribute)target_attribute,
            (GtkConstraintRelation)relation,
            constant,
            strength
        );
    }
    return gtk_constraint_new(
        target,
        (GtkConstraintAttribute)target_attribute,
        (GtkConstraintRelation)relation,
        source,
        (GtkConstraintAttribute)source_attribute,
        multiplier,
        constant,
        strength
    );
}

GtkConstraint *ultra_gtk_constraint_create(
    GtkWidget *parent,
    GtkWidget *target,
    int target_attribute,
    int relation,
    GtkWidget *source,
    int source_attribute,
    double multiplier,
    double constant,
    int strength
) {
    GtkConstraint *constraint = ultra_gtk_constraint_new_detached(
        parent,
        target,
        target_attribute,
        relation,
        source,
        source_attribute,
        multiplier,
        constant,
        strength
    );
    if (constraint == NULL) {
        return NULL;
    }

    g_object_ref(constraint);
    gtk_constraint_layout_add_constraint(GTK_CONSTRAINT_LAYOUT(gtk_widget_get_layout_manager(parent)), constraint);
    if (gtk_widget_get_root(parent) != NULL) {
        ultra_gtk_constraint_prime_measure_postorder(parent);
    }
    return constraint;
}

static gboolean ultra_gtk_constraint_model_contains(GtkConstraintLayout *layout, GtkConstraint *constraint) {
    GListModel *model = gtk_constraint_layout_observe_constraints(layout);
    const guint count = g_list_model_get_n_items(model);
    gboolean found = FALSE;
    for (guint index = 0; index < count; index++) {
        GtkConstraint *item = GTK_CONSTRAINT(g_list_model_get_item(model, index));
        if (item == NULL) {
            continue;
        }
        found = found || item == constraint;
        g_object_unref(item);
    }
    g_object_unref(model);
    return found;
}

static gboolean ultra_gtk_constraint_detach(GtkConstraintLayout *layout, GtkConstraint *constraint) {
    if (!ultra_gtk_constraint_model_contains(layout, constraint)) {
        return FALSE;
    }

    if (gtk_constraint_is_attached(constraint)) {
        gtk_constraint_layout_remove_constraint(layout, constraint);
        g_object_unref(constraint);
        return TRUE;
    }

    GListModel *model = gtk_constraint_layout_observe_constraints(layout);
    GPtrArray *constraints = g_ptr_array_new();
    gboolean found = FALSE;
    const guint count = g_list_model_get_n_items(model);
    for (guint index = 0; index < count; index++) {
        GtkConstraint *item = GTK_CONSTRAINT(g_list_model_get_item(model, index));
        if (item == NULL) {
            continue;
        }
        found = found || item == constraint;
        g_ptr_array_add(constraints, item);
    }
    g_object_unref(model);

    if (!found) {
        for (guint index = 0; index < constraints->len; index++) {
            g_object_unref(g_ptr_array_index(constraints, index));
        }
        g_ptr_array_free(constraints, TRUE);
        return FALSE;
    }

    gtk_constraint_layout_remove_all_constraints(layout);
    for (guint index = 0; index < constraints->len; index++) {
        GtkConstraint *item = GTK_CONSTRAINT(g_ptr_array_index(constraints, index));
        if (item == constraint) {
            g_object_unref(item);
        } else {
            gtk_constraint_layout_add_constraint(layout, item);
        }
    }
    g_ptr_array_free(constraints, TRUE);
    g_object_unref(constraint);
    return TRUE;
}

static void ultra_gtk_constraint_rebuild_host(GtkWidget *host) {
    if (!ultra_gtk_is_constraint_view(host)) {
        return;
    }

    GtkConstraintLayout *old_layout = GTK_CONSTRAINT_LAYOUT(gtk_widget_get_layout_manager(host));

    GListModel *model = gtk_constraint_layout_observe_constraints(old_layout);
    const guint count = g_list_model_get_n_items(model);

    GtkConstraint **items = count > 0 ? g_new(GtkConstraint *, count) : NULL;
    if (count > 0 && items == NULL) {
        g_object_unref(model);
        return;
    }

    guint kept = 0;
    for (guint index = 0; index < count; index++) {
        GtkConstraint *item = GTK_CONSTRAINT(g_list_model_get_item(model, index));
        if (item == NULL) {
            continue;
        }
        items[kept++] = item;
    }

    g_object_unref(model);

    GtkLayoutManager *fresh_layout = gtk_constraint_layout_new();
    if (fresh_layout == NULL) {
        for (guint index = 0; index < kept; index++) {
            g_object_unref(items[index]);
        }
        g_free(items);
        return;
    }

    gtk_constraint_layout_remove_all_constraints(old_layout);
    gtk_widget_set_layout_manager(host, fresh_layout);

    for (guint index = 0; index < kept; index++) {
        gtk_constraint_layout_add_constraint(GTK_CONSTRAINT_LAYOUT(fresh_layout), items[index]);
    }

    g_free(items);
}

static void ultra_gtk_constraint_rebuild_manager_chain(GtkWidget *mutated_host) {
    ultra_gtk_constraint_rebuild_host(mutated_host);

    for (GtkWidget *ancestor = gtk_widget_get_parent(mutated_host);
         ancestor != NULL;
         ancestor = gtk_widget_get_parent(ancestor)) {
        if (ultra_gtk_is_constraint_view(ancestor)) {
            ultra_gtk_constraint_rebuild_host(ancestor);
        }
    }
}

gboolean ultra_gtk_constraint_remove(GtkWidget *parent, GtkConstraint *constraint) {
    if (!ultra_gtk_is_constraint_view(parent) || constraint == NULL) {
        return FALSE;
    }

    const gboolean detached = ultra_gtk_constraint_detach(
        GTK_CONSTRAINT_LAYOUT(gtk_widget_get_layout_manager(parent)),
        constraint
    );
    if (detached && gtk_widget_get_root(parent) != NULL) {
        ultra_gtk_constraint_rebuild_manager_chain(parent);
        ultra_gtk_constraint_prime_measure_postorder(parent);
    }
    return detached;
}

GtkConstraint *ultra_gtk_constraint_replace(
    GtkWidget *parent,
    GtkConstraint *old_constraint,
    GtkWidget *target,
    int target_attribute,
    int relation,
    GtkWidget *source,
    int source_attribute,
    double multiplier,
    double constant,
    int strength
) {
    if (old_constraint == NULL || !ultra_gtk_is_constraint_view(parent)) {
        return NULL;
    }

    GtkConstraintLayout *layout = GTK_CONSTRAINT_LAYOUT(gtk_widget_get_layout_manager(parent));

    GtkConstraint *replacement = ultra_gtk_constraint_new_detached(
        parent,
        target,
        target_attribute,
        relation,
        source,
        source_attribute,
        multiplier,
        constant,
        strength
    );
    if (replacement == NULL) {
        return NULL;
    }

    if (!ultra_gtk_constraint_model_contains(layout, old_constraint) ||
        !ultra_gtk_constraint_detach(layout, old_constraint)) {
        g_object_unref(replacement);
        return NULL;
    }

    g_object_ref(replacement);
    gtk_constraint_layout_add_constraint(layout, replacement);
    if (gtk_widget_get_root(parent) != NULL) {
        ultra_gtk_constraint_rebuild_manager_chain(parent);
        ultra_gtk_constraint_prime_measure_postorder(parent);
    }
    return replacement;
}

void ultra_gtk_constraint_release(GtkConstraint *constraint) {
    if (constraint != NULL) {
        g_object_unref(constraint);
    }
}

int ultra_gtk_constraint_count(GtkWidget *parent) {
    if (!ultra_gtk_is_constraint_view(parent)) {
        return 0;
    }

    GListModel *constraints = gtk_constraint_layout_observe_constraints(
        GTK_CONSTRAINT_LAYOUT(gtk_widget_get_layout_manager(parent))
    );
    const guint count = g_list_model_get_n_items(constraints);
    g_object_unref(constraints);
    return (int)count;
}

int ultra_gtk_constraint_get_target_attribute(GtkConstraint *constraint) {
    return constraint == NULL ? -1 : (int)gtk_constraint_get_target_attribute(constraint);
}

int ultra_gtk_constraint_get_source_attribute(GtkConstraint *constraint) {
    return constraint == NULL ? -1 : (int)gtk_constraint_get_source_attribute(constraint);
}

int ultra_gtk_constraint_get_relation(GtkConstraint *constraint) {
    return constraint == NULL ? 0 : (int)gtk_constraint_get_relation(constraint);
}

double ultra_gtk_constraint_get_multiplier(GtkConstraint *constraint) {
    return constraint == NULL ? 0.0 : gtk_constraint_get_multiplier(constraint);
}

double ultra_gtk_constraint_get_constant(GtkConstraint *constraint) {
    return constraint == NULL ? 0.0 : gtk_constraint_get_constant(constraint);
}

int ultra_gtk_constraint_get_strength(GtkConstraint *constraint) {
    return constraint == NULL ? 0 : gtk_constraint_get_strength(constraint);
}

gboolean ultra_gtk_constraint_is_attached(GtkConstraint *constraint) {
    return constraint != NULL && gtk_constraint_is_attached(constraint);
}
GtkWidget *ultra_gtk_button_new(const char *label) { return GTK_WIDGET(gtk_button_new_with_label(label)); }
const char *ultra_gtk_button_get_label(GtkWidget *button) { return gtk_button_get_label(GTK_BUTTON(button)); }
void ultra_gtk_button_set_label(GtkWidget *button, const char *label) { gtk_button_set_label(GTK_BUTTON(button), label); }
GtkWidget *ultra_gtk_label_new(const char *text) { return GTK_WIDGET(gtk_label_new(text)); }
const char *ultra_gtk_label_get_text(GtkWidget *label) { return gtk_label_get_text(GTK_LABEL(label)); }
void ultra_gtk_label_set_text(GtkWidget *label, const char *text) { gtk_label_set_text(GTK_LABEL(label), text); }
GtkWidget *ultra_gtk_window_new(void) { return GTK_WIDGET(gtk_window_new()); }
GtkWidget *ultra_gtk_application_window_new(GtkApplication *application) { return GTK_WIDGET(gtk_application_window_new(application)); }
const char *ultra_gtk_window_get_title(GtkWidget *window) { return gtk_window_get_title(GTK_WINDOW(window)); }
void ultra_gtk_window_set_title(GtkWidget *window, const char *title) { gtk_window_set_title(GTK_WINDOW(window), title); }
void ultra_gtk_window_set_default_size(GtkWidget *window, int width, int height) { gtk_window_set_default_size(GTK_WINDOW(window), width, height); }
void ultra_gtk_window_set_child(GtkWidget *window, GtkWidget *child) { gtk_window_set_child(GTK_WINDOW(window), child); }
void ultra_gtk_window_present(GtkWidget *window) {
    GtkWidget *child = gtk_window_get_child(GTK_WINDOW(window));
    if (child != NULL) {
        ultra_gtk_constraint_prime_measure_postorder(child);
    }
    gtk_window_present(GTK_WINDOW(window));
}
gulong ultra_gtk_application_connect_activate(GtkApplication *application, UltraGTKApplicationActivateCallback callback, gpointer data) { return g_signal_connect(application, "activate", G_CALLBACK(callback), data); }
void ultra_gtk_application_disconnect_activate(GtkApplication *application, gulong handler_id) { if (handler_id != 0) { g_signal_handler_disconnect(application, handler_id); } }
int ultra_gtk_application_run(GtkApplication *application) { return g_application_run(G_APPLICATION(application), 0, NULL); }
void ultra_gtk_application_quit(GtkApplication *application) { g_application_quit(G_APPLICATION(application)); }

/* Image foundation ownership ledger.
 *
 * One attempt owns exactly one GFile, observes at most one GError and exports at most one
 * owned GdkTexture. Every exit route passes through `ultra_gtk_texture_load_cleanup`, so no
 * early return can bypass a release.
 */
static char *ultra_gtk_texture_load_cleanup(GFile *file, GError *error, gpointer texture, char *message) {
    if (file != NULL) {
        g_object_unref(file);
    }
    if (error != NULL) {
        g_error_free(error);
    }
    if (texture != NULL && message != NULL) {
        /* A successful decode must not carry an error message. */
        g_free(message);
        message = NULL;
    }
    return message;
}

gpointer ultra_gtk_texture_new_from_local_file(const char *path, char **out_error_message) {
    GFile *file = NULL;
    GError *error = NULL;
    gpointer texture = NULL;
    char *message = NULL;

    if (out_error_message == NULL) {
        return NULL;
    }
    *out_error_message = NULL;

    if (path == NULL || path[0] == '\0') {
        message = g_strdup("no trusted local file path was supplied");
        *out_error_message = ultra_gtk_texture_load_cleanup(file, error, texture, message);
        return NULL;
    }

    file = g_file_new_for_path(path);
    if (file == NULL) {
        message = g_strdup("GFile construction failed");
        *out_error_message = ultra_gtk_texture_load_cleanup(file, error, texture, message);
        return NULL;
    }

    texture = gdk_texture_new_from_file(file, &error);
    if (texture == NULL) {
        /* Copy the message while the GError is still alive; it is freed in the epilogue. */
        message = g_strdup(error != NULL ? error->message : "local image decode failed");
    }

    *out_error_message = ultra_gtk_texture_load_cleanup(file, error, texture, message);
    return texture;
}

void ultra_gtk_free_string(char *value) {
    if (value != NULL) {
        g_free(value);
    }
}

int ultra_gtk_texture_get_width(gpointer texture) {
    return texture == NULL ? 0 : gdk_texture_get_width(GDK_TEXTURE(texture));
}

int ultra_gtk_texture_get_height(gpointer texture) {
    return texture == NULL ? 0 : gdk_texture_get_height(GDK_TEXTURE(texture));
}

GtkWidget *ultra_gtk_picture_new(void) { return gtk_picture_new(); }

void ultra_gtk_picture_set_paintable(GtkWidget *picture, gpointer paintable) {
    gtk_picture_set_paintable(GTK_PICTURE(picture), GDK_PAINTABLE(paintable));
}

gpointer ultra_gtk_picture_get_paintable(GtkWidget *picture) {
    GdkPaintable *paintable = gtk_picture_get_paintable(GTK_PICTURE(picture));
    return paintable == NULL ? NULL : G_OBJECT(paintable);
}

void ultra_gtk_picture_set_content_fit(GtkWidget *picture, int content_fit) {
#if GTK_CHECK_VERSION(4,8,0)
    gtk_picture_set_content_fit(GTK_PICTURE(picture), content_fit == 0 ? GTK_CONTENT_FIT_FILL : GTK_CONTENT_FIT_CONTAIN);
#else
    gtk_picture_set_keep_aspect_ratio(GTK_PICTURE(picture), content_fit == 0 ? FALSE : TRUE);
#endif
}

int ultra_gtk_picture_get_content_fit(GtkWidget *picture) {
#if GTK_CHECK_VERSION(4,8,0)
    return gtk_picture_get_content_fit(GTK_PICTURE(picture)) == GTK_CONTENT_FIT_CONTAIN ? 1 : 0;
#else
    return gtk_picture_get_keep_aspect_ratio(GTK_PICTURE(picture)) != FALSE ? 1 : 0;
#endif
}

void ultra_gtk_picture_set_can_shrink(GtkWidget *picture, gboolean can_shrink) {
    gtk_picture_set_can_shrink(GTK_PICTURE(picture), can_shrink);
}

gboolean ultra_gtk_picture_get_can_shrink(GtkWidget *picture) {
    return gtk_picture_get_can_shrink(GTK_PICTURE(picture));
}
