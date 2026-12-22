#include <libsecret/secret.h>
#include <stdlib.h>

static const SecretSchema swift_openui_keychain_schema = {
    "com.swiftopenui.security.generic-password", SECRET_SCHEMA_NONE,
    {
        { "service", SECRET_SCHEMA_ATTRIBUTE_STRING },
        { "account", SECRET_SCHEMA_ATTRIBUTE_STRING },
        { "access-group", SECRET_SCHEMA_ATTRIBUTE_STRING },
        { NULL, 0 }
    }
};

static inline gboolean swift_openui_secret_store(
    const char *service, const char *account, const char *access_group,
    const char *label, const char *password, GError **error
) {
    return secret_password_store_sync(
        &swift_openui_keychain_schema, SECRET_COLLECTION_DEFAULT, label, password,
        NULL, error, "service", service, "account", account,
        "access-group", access_group, NULL
    );
}

static inline char *swift_openui_secret_lookup(
    const char *service, const char *account, const char *access_group, GError **error
) {
    return secret_password_lookup_sync(
        &swift_openui_keychain_schema, NULL, error, "service", service,
        "account", account, "access-group", access_group, NULL
    );
}

static inline gboolean swift_openui_secret_clear(
    const char *service, const char *account, const char *access_group, GError **error
) {
    return secret_password_clear_sync(
        &swift_openui_keychain_schema, NULL, error, "service", service,
        "account", account, "access-group", access_group, NULL
    );
}

static inline GList *swift_openui_secret_list(
    const char *service, const char *account, const char *access_group, gboolean with_secrets, GError **error
) {
    GHashTable *attributes = g_hash_table_new(g_str_hash, g_str_equal);
    g_hash_table_insert(attributes, (gpointer)"service", (gpointer)service);
    if (account != NULL) g_hash_table_insert(attributes, (gpointer)"account", (gpointer)account);
    if (access_group != NULL) g_hash_table_insert(attributes, (gpointer)"access-group", (gpointer)access_group);
    GList *items = secret_service_search_sync(
        NULL, &swift_openui_keychain_schema, attributes,
        with_secrets ? (SECRET_SEARCH_ALL | SECRET_SEARCH_UNLOCK | SECRET_SEARCH_LOAD_SECRETS) : SECRET_SEARCH_ALL,
        NULL, error
    );
    g_hash_table_unref(attributes);
    return items;
}

static inline char *swift_openui_secret_item_attribute(SecretItem *item, const char *name) {
    GHashTable *attributes = secret_item_get_attributes(item);
    char *value = g_strdup((const char *)g_hash_table_lookup(attributes, name));
    g_hash_table_unref(attributes);
    return value;
}

static inline SecretValue *swift_openui_secret_item_secret(SecretItem *item) {
    return secret_item_get_secret(item);
}

static inline char *swift_openui_secret_item_label(SecretItem *item) {
    return secret_item_get_label(item);
}

static inline void swift_openui_secret_list_free(GList *items) {
    g_list_free_full(items, g_object_unref);
}
