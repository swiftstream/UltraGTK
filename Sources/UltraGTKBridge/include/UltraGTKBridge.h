#ifndef ULTRA_GTK_BRIDGE_H
#define ULTRA_GTK_BRIDGE_H

#include <gtk/gtk.h>
#include "UltraGTKMainLoopBridge.h"
#include "UltraGTKSignalBridge.h"
#include "UltraGTKNotebookBridge.h"
#include "UltraGTKListBridge.h"
#include "UltraGTKGraphicsCanvasBridge.h"

GtkWindow *ultra_gtk_cast_window(GtkWidget *widget);
GtkApplicationWindow *ultra_gtk_cast_application_window(GtkWidget *widget);
GtkBox *ultra_gtk_cast_box(GtkWidget *widget);
GtkLabel *ultra_gtk_cast_label(GtkWidget *widget);
GtkButton *ultra_gtk_cast_button(GtkWidget *widget);
GtkEntry *ultra_gtk_cast_entry(GtkWidget *widget);
GtkScrolledWindow *ultra_gtk_cast_scrolled_window(GtkWidget *widget);
GApplication *ultra_gtk_cast_g_application(GtkApplication *application);
GtkEditable *ultra_gtk_cast_editable(GtkWidget *widget);

typedef void (*UltraGTKApplicationActivateCallback)(GtkApplication *, gpointer);
typedef void (*UltraGTKWeakNotify)(gpointer, GObject *);
gboolean ultra_gtk_is_widget(gpointer object);
gboolean ultra_gtk_is_button(gpointer object);
gboolean ultra_gtk_is_label(gpointer object);
gboolean ultra_gtk_is_box(gpointer object);
gboolean ultra_gtk_is_entry(gpointer object);
gboolean ultra_gtk_is_window(gpointer object);
gboolean ultra_gtk_is_scrolled_window(gpointer object);
GObject *ultra_gtk_plain_object_new(void);
GtkWidget *ultra_gtk_widget_new_box(void);
GtkWidget *ultra_gtk_constraint_view_new(void);
GtkWidget *ultra_gtk_widget_ref_sink(GtkWidget *widget);
GtkWidget *ultra_gtk_widget_ref(GtkWidget *widget);
void ultra_gtk_widget_unref(GtkWidget *widget);
gboolean ultra_gtk_is_constraint_view(GtkWidget *widget);
void ultra_gtk_object_weak_ref(GObject *object, UltraGTKWeakNotify notify, gpointer data);
void ultra_gtk_box_append(GtkWidget *box, GtkWidget *child);
void ultra_gtk_box_remove(GtkWidget *box, GtkWidget *child);
gboolean ultra_gtk_constraint_view_add_child(GtkWidget *parent, GtkWidget *child);
gboolean ultra_gtk_constraint_view_remove_child(GtkWidget *parent, GtkWidget *child);
gboolean ultra_gtk_constraint_project_attribute(GtkWidget *widget, int attribute, int *native_attribute, double *offset);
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
);
gboolean ultra_gtk_constraint_remove(GtkWidget *parent, GtkConstraint *constraint);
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
);
void ultra_gtk_constraint_release(GtkConstraint *constraint);
int ultra_gtk_constraint_count(GtkWidget *parent);
int ultra_gtk_constraint_get_target_attribute(GtkConstraint *constraint);
int ultra_gtk_constraint_get_source_attribute(GtkConstraint *constraint);
int ultra_gtk_constraint_get_relation(GtkConstraint *constraint);
double ultra_gtk_constraint_get_multiplier(GtkConstraint *constraint);
double ultra_gtk_constraint_get_constant(GtkConstraint *constraint);
int ultra_gtk_constraint_get_strength(GtkConstraint *constraint);
gboolean ultra_gtk_constraint_is_attached(GtkConstraint *constraint);
GtkWidget *ultra_gtk_button_new(const char *label);
const char *ultra_gtk_button_get_label(GtkWidget *button);
void ultra_gtk_button_set_label(GtkWidget *button, const char *label);
GtkWidget *ultra_gtk_label_new(const char *text);
const char *ultra_gtk_label_get_text(GtkWidget *label);
void ultra_gtk_label_set_text(GtkWidget *label, const char *text);
GtkWidget *ultra_gtk_window_new(void);
GtkWidget *ultra_gtk_application_window_new(GtkApplication *application);
const char *ultra_gtk_window_get_title(GtkWidget *window);
void ultra_gtk_window_set_title(GtkWidget *window, const char *title);
void ultra_gtk_window_set_default_size(GtkWidget *window, int width, int height);
void ultra_gtk_window_set_child(GtkWidget *window, GtkWidget *child);
void ultra_gtk_window_present(GtkWidget *window);
gulong ultra_gtk_application_connect_activate(GtkApplication *application, UltraGTKApplicationActivateCallback callback, gpointer data);
void ultra_gtk_application_disconnect_activate(GtkApplication *application, gulong handler_id);
int ultra_gtk_application_run(GtkApplication *application);
void ultra_gtk_application_quit(GtkApplication *application);

gpointer ultra_gtk_texture_new_from_local_file(const char *path, char **out_error_message);
void ultra_gtk_free_string(char *value);
int ultra_gtk_texture_get_width(gpointer texture);
int ultra_gtk_texture_get_height(gpointer texture);
GtkWidget *ultra_gtk_picture_new(void);
void ultra_gtk_picture_set_paintable(GtkWidget *picture, gpointer paintable);
gpointer ultra_gtk_picture_get_paintable(GtkWidget *picture);
void ultra_gtk_picture_set_content_fit(GtkWidget *picture, int content_fit);
int ultra_gtk_picture_get_content_fit(GtkWidget *picture);
void ultra_gtk_picture_set_can_shrink(GtkWidget *picture, gboolean can_shrink);
gboolean ultra_gtk_picture_get_can_shrink(GtkWidget *picture);

#endif
