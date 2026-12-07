#include "UltraGTKListBridge.h"

typedef struct UltraGTKListFactoryContext {
    UltraGTKListItemCallback bind_callback;
    UltraGTKListItemCallback unbind_callback;
    UltraGTKListContextDestroy context_destroy;
    gpointer context;
} UltraGTKListFactoryContext;

static void ultra_gtk_list_factory_context_destroy(gpointer data) {
    UltraGTKListFactoryContext *factory_context = data;
    if (factory_context == NULL) {
        return;
    }
    if (factory_context->context_destroy != NULL) {
        factory_context->context_destroy(factory_context->context);
    }
    g_free(factory_context);
}

static void ultra_gtk_list_factory_bind(
    GtkSignalListItemFactory *factory,
    gpointer item,
    gpointer data
) {
    (void)factory;
    UltraGTKListFactoryContext *factory_context = data;
    if (factory_context != NULL && factory_context->bind_callback != NULL) {
        factory_context->bind_callback(factory_context->context, item);
    }
}

static void ultra_gtk_list_factory_unbind(
    GtkSignalListItemFactory *factory,
    gpointer item,
    gpointer data
) {
    (void)factory;
    UltraGTKListFactoryContext *factory_context = data;
    if (factory_context != NULL && factory_context->unbind_callback != NULL) {
        factory_context->unbind_callback(factory_context->context, item);
    }
}

GtkWidget *ultra_gtk_list_scroll_root_new(
    UltraGTKListItemCallback bind_callback,
    UltraGTKListItemCallback unbind_callback,
    gpointer context,
    UltraGTKListContextDestroy context_destroy,
    gpointer *out_store,
    gpointer *out_list_view
) {
    if (out_store == NULL || out_list_view == NULL) {
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        return NULL;
    }
    *out_store = NULL;
    *out_list_view = NULL;

    GListStore *store = g_list_store_new(G_TYPE_OBJECT);
    GtkListItemFactory *factory = gtk_signal_list_item_factory_new();
    GtkWidget *scroller = gtk_scrolled_window_new();
    if (store == NULL || factory == NULL || scroller == NULL) {
        if (store != NULL) {
            g_object_unref(store);
        }
        if (factory != NULL) {
            g_object_unref(factory);
        }
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        if (scroller != NULL) {
            g_object_unref(scroller);
        }
        return NULL;
    }

    UltraGTKListFactoryContext *factory_context = g_new0(UltraGTKListFactoryContext, 1);
    factory_context->bind_callback = bind_callback;
    factory_context->unbind_callback = unbind_callback;
    factory_context->context_destroy = context_destroy;
    factory_context->context = context;
    g_object_set_data_full(
        G_OBJECT(factory),
        "ultra-gtk-list-factory-context",
        factory_context,
        ultra_gtk_list_factory_context_destroy
    );
    g_signal_connect(factory, "bind", G_CALLBACK(ultra_gtk_list_factory_bind), factory_context);
    g_signal_connect(factory, "unbind", G_CALLBACK(ultra_gtk_list_factory_unbind), factory_context);

    GtkNoSelection *selection = gtk_no_selection_new(G_LIST_MODEL(g_object_ref(store)));
    if (selection == NULL) {
        g_object_unref(factory);
        g_object_unref(store);
        g_object_unref(scroller);
        return NULL;
    }

    GtkWidget *list_widget = gtk_list_view_new(GTK_SELECTION_MODEL(selection), factory);
    if (list_widget == NULL) {
        g_object_unref(factory);
        g_object_unref(selection);
        g_object_unref(store);
        g_object_unref(scroller);
        return NULL;
    }

    gtk_scrolled_window_set_child(GTK_SCROLLED_WINDOW(scroller), list_widget);
    *out_store = store;
    *out_list_view = GTK_LIST_VIEW(list_widget);
    return scroller;
}

GObject *ultra_gtk_list_row_token_new(void) {
    return g_object_new(G_TYPE_OBJECT, NULL);
}

void ultra_gtk_list_store_append(gpointer store, gpointer token) {
    if (store != NULL && token != NULL) {
        g_list_store_append(G_LIST_STORE(store), G_OBJECT(token));
    }
}

void ultra_gtk_list_store_splice(
    gpointer store,
    guint position,
    guint n_removals,
    gpointer *additions,
    guint n_additions
) {
    if (store != NULL) {
        g_list_store_splice(
            G_LIST_STORE(store),
            position,
            n_removals,
            additions,
            n_additions
        );
    }
}

guint ultra_gtk_list_store_count(gpointer store) {
    return store == NULL ? 0 : g_list_model_get_n_items(G_LIST_MODEL(store));
}

gboolean ultra_gtk_list_store_matches_range(
    gpointer store,
    guint position,
    const gpointer *expected_tokens,
    guint expected_count
) {
    if (store == NULL || (expected_count > 0 && expected_tokens == NULL)) {
        return FALSE;
    }

    GListModel *model = G_LIST_MODEL(store);
    guint item_count = g_list_model_get_n_items(model);
    if (position > item_count || expected_count > item_count - position) {
        return FALSE;
    }

    for (guint offset = 0; offset < expected_count; offset++) {
        gpointer actual = g_list_model_get_item(model, position + offset);
        gboolean matches = actual != NULL && actual == expected_tokens[offset];
        if (actual != NULL) {
            g_object_unref(actual);
        }
        if (!matches) {
            return FALSE;
        }
    }

    return TRUE;
}

gpointer ultra_gtk_list_item_get_item(gpointer item) {
    return item == NULL ? NULL : gtk_list_item_get_item(GTK_LIST_ITEM(item));
}

GtkWidget *ultra_gtk_list_item_get_child(gpointer item) {
    return item == NULL ? NULL : gtk_list_item_get_child(GTK_LIST_ITEM(item));
}

void ultra_gtk_list_item_set_child(gpointer item, GtkWidget *child) {
    if (item != NULL) {
        gtk_list_item_set_child(GTK_LIST_ITEM(item), child);
    }
}

gboolean ultra_gtk_list_item_has_parented_child(gpointer item, GtkWidget *child) {
    if (item == NULL || child == NULL) {
        return FALSE;
    }
    // GtkListItem is a GObject, not a GtkWidget. Its public child relation is the exact
    // association authority; the parent check confirms GTK has installed that child natively.
    return gtk_list_item_get_child(GTK_LIST_ITEM(item)) == child
        && gtk_widget_get_parent(child) != NULL;
}

gboolean ultra_gtk_list_view_scroll_to_nearest(gpointer list_view, guint position) {
    if (list_view == NULL) {
        return FALSE;
    }

#if GTK_CHECK_VERSION(4, 12, 0)
    gtk_list_view_scroll_to(
        GTK_LIST_VIEW(list_view),
        position,
        GTK_LIST_SCROLL_NONE,
        NULL
    );
    return TRUE;
#else
    GVariant *argument = g_variant_ref_sink(g_variant_new_uint32(position));
    gboolean activated = gtk_widget_activate_action_variant(
        GTK_WIDGET(list_view),
        "list.scroll-to-item",
        argument
    );
    g_variant_unref(argument);
    return activated;
#endif
}

typedef struct UltraGTKListNavigationMapContext {
    UltraGTKListNavigationMapCallback callback;
    UltraGTKListContextDestroy context_destroy;
    gpointer context;
    gboolean is_scroller;
    gboolean did_map;
} UltraGTKListNavigationMapContext;

static void ultra_gtk_list_navigation_map_context_destroy(gpointer data, GClosure *closure) {
    (void)closure;
    UltraGTKListNavigationMapContext *map_context = data;
    if (map_context == NULL) {
        return;
    }
    if (map_context->context_destroy != NULL) {
        map_context->context_destroy(map_context->context);
    }
    g_free(map_context);
}

static void ultra_gtk_list_navigation_map_signal(GtkWidget *widget, gpointer data) {
    (void)widget;
    UltraGTKListNavigationMapContext *map_context = data;
    if (map_context != NULL && map_context->callback != NULL) {
        map_context->callback(
            map_context->context,
            map_context->is_scroller,
            map_context->did_map
        );
    }
}

static gulong ultra_gtk_list_connect_navigation_map_signal(
    GtkWidget *widget,
    const gchar *signal_name,
    gboolean is_scroller,
    gboolean did_map,
    UltraGTKListNavigationMapCallback callback,
    gpointer context,
    UltraGTKListContextDestroy context_destroy
) {
    UltraGTKListNavigationMapContext *map_context = g_new0(
        UltraGTKListNavigationMapContext,
        1
    );
    if (map_context == NULL) {
        if (context_destroy != NULL) {
            context_destroy(context);
        }
        return 0;
    }
    map_context->callback = callback;
    map_context->context_destroy = context_destroy;
    map_context->context = context;
    map_context->is_scroller = is_scroller;
    map_context->did_map = did_map;

    gulong identifier = g_signal_connect_data(
        widget,
        signal_name,
        G_CALLBACK(ultra_gtk_list_navigation_map_signal),
        map_context,
        ultra_gtk_list_navigation_map_context_destroy,
        G_CONNECT_DEFAULT
    );
    if (identifier == 0) {
        ultra_gtk_list_navigation_map_context_destroy(map_context, NULL);
    }
    return identifier;
}

gboolean ultra_gtk_list_connect_navigation_map_signals(
    GtkWidget *scroller,
    GtkWidget *list_view,
    UltraGTKListNavigationMapCallback callback,
    gpointer scroller_map_context,
    gpointer scroller_unmap_context,
    gpointer list_map_context,
    gpointer list_unmap_context,
    UltraGTKListContextDestroy context_destroy
) {
    if (scroller == NULL || list_view == NULL || callback == NULL) {
        if (context_destroy != NULL) {
            context_destroy(scroller_map_context);
            context_destroy(scroller_unmap_context);
            context_destroy(list_map_context);
            context_destroy(list_unmap_context);
        }
        return FALSE;
    }

    gulong scroller_map = ultra_gtk_list_connect_navigation_map_signal(
        scroller,
        "map",
        TRUE,
        TRUE,
        callback,
        scroller_map_context,
        context_destroy
    );
    gulong scroller_unmap = ultra_gtk_list_connect_navigation_map_signal(
        scroller,
        "unmap",
        TRUE,
        FALSE,
        callback,
        scroller_unmap_context,
        context_destroy
    );
    gulong list_map = ultra_gtk_list_connect_navigation_map_signal(
        list_view,
        "map",
        FALSE,
        TRUE,
        callback,
        list_map_context,
        context_destroy
    );
    gulong list_unmap = ultra_gtk_list_connect_navigation_map_signal(
        list_view,
        "unmap",
        FALSE,
        FALSE,
        callback,
        list_unmap_context,
        context_destroy
    );
    return scroller_map != 0
        && scroller_unmap != 0
        && list_map != 0
        && list_unmap != 0;
}
