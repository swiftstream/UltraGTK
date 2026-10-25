#include "UltraGTKBridge.h"

gboolean ultra_gtk_is_widget(gpointer object) {
    return object != NULL && GTK_IS_WIDGET(object);
}

gboolean ultra_gtk_is_button(gpointer object) {
    return object != NULL && GTK_IS_BUTTON(object);
}

gboolean ultra_gtk_is_label(gpointer object) {
    return object != NULL && GTK_IS_LABEL(object);
}

gboolean ultra_gtk_is_box(gpointer object) {
    return object != NULL && GTK_IS_BOX(object);
}

gboolean ultra_gtk_is_entry(gpointer object) {
    return object != NULL && GTK_IS_ENTRY(object);
}

gboolean ultra_gtk_is_window(gpointer object) {
    return object != NULL && GTK_IS_WINDOW(object);
}

gboolean ultra_gtk_is_scrolled_window(gpointer object) {
    return object != NULL && GTK_IS_SCROLLED_WINDOW(object);
}

GObject *ultra_gtk_plain_object_new(void) {
    return g_object_new(G_TYPE_OBJECT, NULL);
}

GtkWindow *ultra_gtk_cast_window(GtkWidget *widget) {
    return GTK_WINDOW(widget);
}

GtkApplicationWindow *ultra_gtk_cast_application_window(GtkWidget *widget) {
    return GTK_APPLICATION_WINDOW(widget);
}

GtkBox *ultra_gtk_cast_box(GtkWidget *widget) {
    return GTK_BOX(widget);
}

GtkLabel *ultra_gtk_cast_label(GtkWidget *widget) {
    return GTK_LABEL(widget);
}

GtkButton *ultra_gtk_cast_button(GtkWidget *widget) {
    return GTK_BUTTON(widget);
}

GtkEntry *ultra_gtk_cast_entry(GtkWidget *widget) {
    return GTK_ENTRY(widget);
}

GtkScrolledWindow *ultra_gtk_cast_scrolled_window(GtkWidget *widget) {
    return GTK_SCROLLED_WINDOW(widget);
}

GApplication *ultra_gtk_cast_g_application(GtkApplication *application) {
    return G_APPLICATION(application);
}

GtkEditable *ultra_gtk_cast_editable(GtkWidget *widget) {
    return GTK_EDITABLE(widget);
}
