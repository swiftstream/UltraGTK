#include "UltraGTKBridge.h"

GtkWidget *ultra_gtk_widget_new_box(void) { return gtk_box_new(GTK_ORIENTATION_VERTICAL, 0); }
GtkWidget *ultra_gtk_widget_ref_sink(GtkWidget *widget) { return GTK_WIDGET(g_object_ref_sink(widget)); }
GtkWidget *ultra_gtk_widget_ref(GtkWidget *widget) { return GTK_WIDGET(g_object_ref(widget)); }
void ultra_gtk_widget_unref(GtkWidget *widget) { g_object_unref(widget); }
void ultra_gtk_object_weak_ref(GObject *object, UltraGTKWeakNotify notify, gpointer data) { g_object_weak_ref(object, notify, data); }
void ultra_gtk_box_append(GtkWidget *box, GtkWidget *child) { gtk_box_append(GTK_BOX(box), child); }
void ultra_gtk_box_remove(GtkWidget *box, GtkWidget *child) { gtk_box_remove(GTK_BOX(box), child); }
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
void ultra_gtk_window_present(GtkWidget *window) { gtk_window_present(GTK_WINDOW(window)); }
gulong ultra_gtk_application_connect_activate(GtkApplication *application, UltraGTKApplicationActivateCallback callback, gpointer data) { return g_signal_connect(application, "activate", G_CALLBACK(callback), data); }
void ultra_gtk_application_disconnect_activate(GtkApplication *application, gulong handler_id) { if (handler_id != 0) { g_signal_handler_disconnect(application, handler_id); } }
int ultra_gtk_application_run(GtkApplication *application) { return g_application_run(G_APPLICATION(application), 0, NULL); }
void ultra_gtk_application_quit(GtkApplication *application) { g_application_quit(G_APPLICATION(application)); }
