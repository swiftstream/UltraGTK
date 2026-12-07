#ifndef ULTRA_GTK_LIST_BRIDGE_H
#define ULTRA_GTK_LIST_BRIDGE_H

#include <gtk/gtk.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*UltraGTKListItemCallback)(gpointer context, gpointer item);
typedef void (*UltraGTKListContextDestroy)(gpointer context);
typedef void (*UltraGTKListNavigationMapCallback)(
    gpointer context,
    gboolean is_scroller,
    gboolean did_map
);

// Creates the fixed native list topology and transfers one GListStore reference to out_store.
// The list view remains a child of the returned top-level scrolled window; out_list_view is borrowed.
// The context is consumed on both success and failure, and destroyed with the native factory.
GtkWidget *ultra_gtk_list_scroll_root_new(
    UltraGTKListItemCallback bind_callback,
    UltraGTKListItemCallback unbind_callback,
    gpointer context,
    UltraGTKListContextDestroy context_destroy,
    gpointer *out_store,
    gpointer *out_list_view
);

// A row token is an otherwise-empty GObject whose native pointer is its immutable identity.
GObject *ultra_gtk_list_row_token_new(void);
void ultra_gtk_list_store_append(gpointer store, gpointer token);
void ultra_gtk_list_store_splice(
    gpointer store,
    guint position,
    guint n_removals,
    gpointer *additions,
    guint n_additions
);
guint ultra_gtk_list_store_count(gpointer store);
gboolean ultra_gtk_list_store_matches_range(
    gpointer store,
    guint position,
    const gpointer *expected_tokens,
    guint expected_count
);
gpointer ultra_gtk_list_item_get_item(gpointer item);
GtkWidget *ultra_gtk_list_item_get_child(gpointer item);
void ultra_gtk_list_item_set_child(gpointer item, GtkWidget *child);
gboolean ultra_gtk_list_item_has_parented_child(gpointer item, GtkWidget *child);
gboolean ultra_gtk_list_view_scroll_to_nearest(gpointer list_view, guint position);
gboolean ultra_gtk_list_connect_navigation_map_signals(
    GtkWidget *scroller,
    GtkWidget *list_view,
    UltraGTKListNavigationMapCallback callback,
    gpointer scroller_map_context,
    gpointer scroller_unmap_context,
    gpointer list_map_context,
    gpointer list_unmap_context,
    UltraGTKListContextDestroy context_destroy
);

#ifdef __cplusplus
}
#endif

#endif
