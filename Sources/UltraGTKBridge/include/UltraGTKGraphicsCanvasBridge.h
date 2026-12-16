#ifndef ULTRA_GTK_GRAPHICS_CANVAS_BRIDGE_H
#define ULTRA_GTK_GRAPHICS_CANVAS_BRIDGE_H

#include <gtk/gtk.h>
#include <gsk/gsk.h>

typedef enum UltraGTKGraphicsCanvasEvent {
    ULTRA_GTK_GRAPHICS_CANVAS_MAPPED = 1,
    ULTRA_GTK_GRAPHICS_CANVAS_UNMAPPED = 2,
    ULTRA_GTK_GRAPHICS_CANVAS_ALLOCATED = 3,
    ULTRA_GTK_GRAPHICS_CANVAS_SCALE_CHANGED = 4,
    ULTRA_GTK_GRAPHICS_CANVAS_DISPOSED = 5
} UltraGTKGraphicsCanvasEvent;

typedef void (*UltraGTKGraphicsCanvasCallback)(
    GtkWidget *widget,
    int event,
    int width,
    int height,
    int scale_factor,
    int is_mapped,
    gpointer context
);

typedef gboolean (*UltraGTKGraphicsFrameCallback)(GtkWidget *widget, gpointer context);

GtkWidget *ultra_gtk_graphics_canvas_new(int natural_width, int natural_height);
gboolean ultra_gtk_is_graphics_canvas(GtkWidget *widget);
gboolean ultra_gtk_graphics_canvas_set_callback(
    GtkWidget *widget,
    UltraGTKGraphicsCanvasCallback callback,
    gpointer context,
    GDestroyNotify context_destroy
);
void ultra_gtk_graphics_canvas_clear_callback(GtkWidget *widget);
gboolean ultra_gtk_graphics_canvas_replace_render_node(GtkWidget *widget, GskRenderNode *borrowed_node);
GskRenderNode *ultra_gtk_graphics_canvas_get_render_node(GtkWidget *widget);
/* Takes ownership of context immediately; context_destroy runs on failure or removal. */
guint ultra_gtk_graphics_canvas_add_tick_callback(
    GtkWidget *widget,
    UltraGTKGraphicsFrameCallback callback,
    gpointer context,
    GDestroyNotify context_destroy
);
void ultra_gtk_graphics_canvas_remove_tick_callback(GtkWidget *widget, guint identifier);
gboolean ultra_gtk_graphics_mask_node_supported(void);
GskRenderNode *ultra_gtk_graphics_mask_node_new(
    GskRenderNode *source,
    GskRenderNode *mask
);

#endif
