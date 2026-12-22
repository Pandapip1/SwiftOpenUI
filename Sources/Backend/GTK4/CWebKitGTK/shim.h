#pragma once
#include <webkit/webkit.h>

typedef void (*SwiftOpenUIWebKitLoadChanged)(WebKitWebView *, WebKitLoadEvent, void *);
typedef void (*SwiftOpenUIWebKitPropertyChanged)(WebKitWebView *, GParamSpec *, void *);

static inline gulong swift_openui_webkit_on_load_changed(
    WebKitWebView *view, SwiftOpenUIWebKitLoadChanged callback, void *context
) {
    return g_signal_connect(view, "load-changed", G_CALLBACK(callback), context);
}

static inline gulong swift_openui_webkit_on_title_changed(
    WebKitWebView *view, SwiftOpenUIWebKitPropertyChanged callback, void *context
) {
    return g_signal_connect(view, "notify::title", G_CALLBACK(callback), context);
}

static inline gulong swift_openui_webkit_on_progress_changed(
    WebKitWebView *view, SwiftOpenUIWebKitPropertyChanged callback, void *context
) {
    return g_signal_connect(view, "notify::estimated-load-progress", G_CALLBACK(callback), context);
}

typedef gboolean (*SwiftOpenUIWebKitDecidePolicy)(WebKitWebView *, WebKitPolicyDecision *, WebKitPolicyDecisionType, void *);

static inline gulong swift_openui_webkit_on_decide_policy(
    WebKitWebView *view, SwiftOpenUIWebKitDecidePolicy callback, void *context
) {
    return g_signal_connect(view, "decide-policy", G_CALLBACK(callback), context);
}

/// The URI a navigation or new-window policy decision is about, or NULL for
/// other decisions (such as response decisions). Valid while `decision` is.
static inline const char *swift_openui_webkit_navigation_decision_uri(
    WebKitPolicyDecision *decision, WebKitPolicyDecisionType type
) {
    if (type != WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION &&
        type != WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION)
        return NULL;
    WebKitNavigationAction *action = webkit_navigation_policy_decision_get_navigation_action(
        WEBKIT_NAVIGATION_POLICY_DECISION(decision));
    if (!action) return NULL;
    WebKitURIRequest *request = webkit_navigation_action_get_request(action);
    return request ? webkit_uri_request_get_uri(request) : NULL;
}

/// Whether a navigation policy decision may target the main frame. New-window
/// requests count as main-frame navigations. WebKitGTK only exposes the target
/// frame's name, so a navigation inside an unnamed subframe also reports TRUE:
/// callers that confine navigation err towards confining.
static inline gboolean swift_openui_webkit_navigation_decision_is_main_frame(
    WebKitPolicyDecision *decision, WebKitPolicyDecisionType type
) {
    if (type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) return TRUE;
    if (type != WEBKIT_POLICY_DECISION_TYPE_NAVIGATION_ACTION) return TRUE;
    WebKitNavigationAction *action = webkit_navigation_policy_decision_get_navigation_action(
        WEBKIT_NAVIGATION_POLICY_DECISION(decision));
    if (!action) return TRUE;
    return webkit_navigation_action_get_frame_name(action) == NULL;
}

static inline GtkWidget *swift_openui_webkit_new(gboolean persistent) {
    if (persistent)
        return webkit_web_view_new();
    WebKitNetworkSession *session = webkit_network_session_new_ephemeral();
    GtkWidget *view = GTK_WIDGET(g_object_new(WEBKIT_TYPE_WEB_VIEW, "network-session", session, NULL));
    g_object_unref(session);
    return view;
}

static inline void swift_openui_webkit_add_user_script(
    WebKitWebView *view, const char *source,
    WebKitUserScriptInjectionTime time, gboolean main_frame_only
) {
    WebKitUserScript *script = webkit_user_script_new(
        source,
        main_frame_only ? WEBKIT_USER_CONTENT_INJECT_TOP_FRAME : WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES,
        time, NULL, NULL
    );
    webkit_user_content_manager_add_script(webkit_web_view_get_user_content_manager(view), script);
    webkit_user_script_unref(script);
}

typedef void (*SwiftOpenUIWebKitJavaScriptResult)(const char *, const char *, void *);
static inline void swift_openui_webkit_evaluate_finished(GObject *object, GAsyncResult *result, gpointer data) {
    gpointer *items = data;
    GError *error = NULL;
    JSCValue *value = webkit_web_view_call_async_javascript_function_finish(WEBKIT_WEB_VIEW(object), result, &error);
    char *json = value ? jsc_value_to_json(value, 0) : NULL;
    ((SwiftOpenUIWebKitJavaScriptResult)items[0])(json, error ? error->message : NULL, items[1]);
    g_free(json);
    if (value) g_object_unref(value);
    if (error) g_error_free(error);
    g_free(items);
}

static inline void swift_openui_webkit_evaluate(
    WebKitWebView *view, const char *source, SwiftOpenUIWebKitJavaScriptResult callback, void *context
) {
    gpointer *items = g_new(gpointer, 2); items[0] = (gpointer)callback; items[1] = context;
    char *body = g_strdup_printf("return await (%s);", source);
    webkit_web_view_call_async_javascript_function(view, body, -1, NULL, NULL, NULL, NULL,
                                                    swift_openui_webkit_evaluate_finished, items);
    g_free(body);
}

typedef void (*SwiftOpenUIWebKitCookieResult)(const char *, const char *, const char *, gboolean, void *);
static inline void swift_openui_webkit_cookies_finished(GObject *object, GAsyncResult *result, gpointer data) {
    gpointer *items = data;
    GError *error = NULL;
    GList *cookies = webkit_cookie_manager_get_all_cookies_finish(WEBKIT_COOKIE_MANAGER(object), result, &error);
    for (GList *item = cookies; item; item = item->next) {
        SoupCookie *cookie = item->data;
        ((SwiftOpenUIWebKitCookieResult)items[0])(
            soup_cookie_get_name(cookie), soup_cookie_get_value(cookie), soup_cookie_get_domain(cookie), FALSE, items[1]);
    }
    ((SwiftOpenUIWebKitCookieResult)items[0])(NULL, NULL, NULL, TRUE, items[1]);
    g_list_free_full(cookies, (GDestroyNotify)soup_cookie_free);
    if (error) g_error_free(error);
    g_free(items);
}

static inline void swift_openui_webkit_get_cookies(
    WebKitWebView *view, SwiftOpenUIWebKitCookieResult callback, void *context
) {
    gpointer *items = g_new(gpointer, 2); items[0] = (gpointer)callback; items[1] = context;
    WebKitCookieManager *manager = webkit_network_session_get_cookie_manager(webkit_web_view_get_network_session(view));
    webkit_cookie_manager_get_all_cookies(manager, NULL, swift_openui_webkit_cookies_finished, items);
}

typedef enum {
    SWIFT_OPENUI_WK_VALUE_UNDEFINED,
    SWIFT_OPENUI_WK_VALUE_JSON,
    SWIFT_OPENUI_WK_VALUE_DATE,
    SWIFT_OPENUI_WK_VALUE_UNSUPPORTED
} SwiftOpenUIWKValueKind;

static inline SwiftOpenUIWKValueKind swift_openui_wk_value_classify(JSCValue *value, char **json, double *milliseconds) {
    *json = NULL;
    *milliseconds = 0;
    if (!value || jsc_value_is_undefined(value)) return SWIFT_OPENUI_WK_VALUE_UNDEFINED;
    if (jsc_value_is_function(value)) return SWIFT_OPENUI_WK_VALUE_UNSUPPORTED;
    if (jsc_value_is_object(value)) {
        if (jsc_value_object_is_instance_of(value, "Promise"))
            return SWIFT_OPENUI_WK_VALUE_UNSUPPORTED;
        if (jsc_value_object_is_instance_of(value, "Date")) {
            JSCValue *time = jsc_value_object_invoke_method(value, "getTime", G_TYPE_NONE);
            *milliseconds = jsc_value_to_double(time);
            g_object_unref(time);
            return SWIFT_OPENUI_WK_VALUE_DATE;
        }
    }
    *json = jsc_value_to_json(value, 0);
    return *json ? SWIFT_OPENUI_WK_VALUE_JSON : SWIFT_OPENUI_WK_VALUE_UNSUPPORTED;
}

typedef void (*SwiftOpenUIWKValueResult)(SwiftOpenUIWKValueKind, const char *, double, const char *, void *);

static inline void swift_openui_wk_evaluate_finished(GObject *object, GAsyncResult *result, gpointer data) {
    gpointer *items = data;
    GError *error = NULL;
    JSCValue *value = webkit_web_view_evaluate_javascript_finish(WEBKIT_WEB_VIEW(object), result, &error);
    char *json = NULL;
    double milliseconds = 0;
    gboolean unsupported = error && g_error_matches(error, WEBKIT_JAVASCRIPT_ERROR, WEBKIT_JAVASCRIPT_ERROR_INVALID_RESULT);
    SwiftOpenUIWKValueKind kind = unsupported ? SWIFT_OPENUI_WK_VALUE_UNSUPPORTED
        : error ? SWIFT_OPENUI_WK_VALUE_UNDEFINED
        : swift_openui_wk_value_classify(value, &json, &milliseconds);
    ((SwiftOpenUIWKValueResult)items[0])(kind, json, milliseconds, error && !unsupported ? error->message : NULL, items[1]);
    g_free(json);
    if (value) g_object_unref(value);
    if (error) g_error_free(error);
    g_free(items);
}

static inline void swift_openui_wk_evaluate(
    WebKitWebView *view, const char *source, SwiftOpenUIWKValueResult callback, void *context
) {
    gpointer *items = g_new(gpointer, 2); items[0] = (gpointer)callback; items[1] = context;
    webkit_web_view_evaluate_javascript(view, source, -1, NULL, NULL, NULL, swift_openui_wk_evaluate_finished, items);
}

static inline WebKitWebsitePolicies *swift_openui_wk_website_policies_new(WebKitAutoplayPolicy autoplay) {
    return webkit_website_policies_new_with_policies("autoplay", autoplay, NULL);
}

static inline gboolean swift_openui_wk_settings_set_feature(WebKitSettings *settings, const char *identifier, gboolean enabled) {
    WebKitFeatureList *features = webkit_settings_get_all_features();
    gboolean found = FALSE;
    for (gsize index = 0; index < webkit_feature_list_get_length(features); index++) {
        WebKitFeature *feature = webkit_feature_list_get(features, index);
        if (g_strcmp0(webkit_feature_get_identifier(feature), identifier) == 0) {
            webkit_settings_set_feature_enabled(settings, feature, enabled);
            found = TRUE;
            break;
        }
    }
    webkit_feature_list_unref(features);
    return found;
}

static inline gboolean swift_openui_wk_settings_get_feature(WebKitSettings *settings, const char *identifier) {
    WebKitFeatureList *features = webkit_settings_get_all_features();
    gboolean enabled = FALSE;
    for (gsize index = 0; index < webkit_feature_list_get_length(features); index++) {
        WebKitFeature *feature = webkit_feature_list_get(features, index);
        if (g_strcmp0(webkit_feature_get_identifier(feature), identifier) == 0) {
            enabled = webkit_settings_get_feature_enabled(settings, feature);
            break;
        }
    }
    webkit_feature_list_unref(features);
    return enabled;
}

static inline WebKitWebView *swift_openui_wk_web_view_new(
    WebKitNetworkSession *session, WebKitUserContentManager *manager, WebKitSettings *settings,
    WebKitWebsitePolicies *policies, WebKitWebView *related
) {
    if (related)
        return WEBKIT_WEB_VIEW(g_object_new(WEBKIT_TYPE_WEB_VIEW, "related-view", related,
            "user-content-manager", manager, "settings", settings, "website-policies", policies, NULL));
    return WEBKIT_WEB_VIEW(g_object_new(WEBKIT_TYPE_WEB_VIEW, "network-session", session,
        "user-content-manager", manager, "settings", settings, "website-policies", policies, NULL));
}

static inline void swift_openui_wk_load_request(WebKitWebView *view, const char *uri, const char *const *headers, gsize count) {
    WebKitURIRequest *request = webkit_uri_request_new(uri);
    SoupMessageHeaders *fields = webkit_uri_request_get_http_headers(request);
    for (gsize index = 0; fields && index + 1 < count; index += 2)
        soup_message_headers_replace(fields, headers[index], headers[index + 1]);
    webkit_web_view_load_request(view, request);
    g_object_unref(request);
}

typedef gboolean (*SwiftOpenUIWKLoadFailed)(WebKitWebView *, WebKitLoadEvent, const char *, GError *, void *);
static inline gulong swift_openui_wk_on_load_failed(WebKitWebView *view, SwiftOpenUIWKLoadFailed callback, void *context) {
    return g_signal_connect(view, "load-failed", G_CALLBACK(callback), context);
}

typedef void (*SwiftOpenUIWKProcessTerminated)(WebKitWebView *, WebKitWebProcessTerminationReason, void *);
static inline gulong swift_openui_wk_on_web_process_terminated(WebKitWebView *view, SwiftOpenUIWKProcessTerminated callback, void *context) {
    return g_signal_connect(view, "web-process-terminated", G_CALLBACK(callback), context);
}

typedef GtkWidget *(*SwiftOpenUIWKCreate)(WebKitWebView *, WebKitNavigationAction *, void *);
static inline gulong swift_openui_wk_on_create(WebKitWebView *view, SwiftOpenUIWKCreate callback, void *context) {
    return g_signal_connect(view, "create", G_CALLBACK(callback), context);
}

static inline const char *swift_openui_wk_navigation_action_uri(WebKitNavigationAction *action) {
    WebKitURIRequest *request = action ? webkit_navigation_action_get_request(action) : NULL;
    return request ? webkit_uri_request_get_uri(request) : NULL;
}

static inline WebKitNavigationAction *swift_openui_wk_decision_navigation_action(WebKitPolicyDecision *decision) {
    return webkit_navigation_policy_decision_get_navigation_action(WEBKIT_NAVIGATION_POLICY_DECISION(decision));
}

static inline gboolean swift_openui_wk_response_can_show_mime_type(WebKitPolicyDecision *decision) {
    return webkit_response_policy_decision_is_mime_type_supported(WEBKIT_RESPONSE_POLICY_DECISION(decision));
}

typedef void (*SwiftOpenUIWKScriptMessage)(WebKitUserContentManager *, JSCValue *, void *);
static inline gulong swift_openui_wk_on_script_message(
    WebKitUserContentManager *manager, const char *name, SwiftOpenUIWKScriptMessage callback, void *context
) {
    char *signal = g_strdup_printf("script-message-received::%s", name);
    gulong handler = g_signal_connect(manager, signal, G_CALLBACK(callback), context);
    g_free(signal);
    return handler;
}

static inline void swift_openui_wk_manager_add_script(
    WebKitUserContentManager *manager, const char *source,
    WebKitUserScriptInjectionTime time, gboolean main_frame_only
) {
    WebKitUserScript *script = webkit_user_script_new(
        source,
        main_frame_only ? WEBKIT_USER_CONTENT_INJECT_TOP_FRAME : WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES,
        time, NULL, NULL
    );
    webkit_user_content_manager_add_script(manager, script);
    webkit_user_script_unref(script);
}

typedef void (*SwiftOpenUIWKFilterSaved)(WebKitUserContentFilter *, const char *, void *);
static inline void swift_openui_wk_filter_saved(GObject *object, GAsyncResult *result, gpointer data) {
    gpointer *items = data;
    GError *error = NULL;
    WebKitUserContentFilter *filter = webkit_user_content_filter_store_save_finish(
        WEBKIT_USER_CONTENT_FILTER_STORE(object), result, &error);
    ((SwiftOpenUIWKFilterSaved)items[0])(filter, error ? error->message : NULL, items[1]);
    if (error) g_error_free(error);
    g_free(items);
}

static inline void swift_openui_wk_filter_store_save(
    WebKitUserContentFilterStore *store, const char *identifier, const char *source,
    SwiftOpenUIWKFilterSaved callback, void *context
) {
    gpointer *items = g_new(gpointer, 2); items[0] = (gpointer)callback; items[1] = context;
    GBytes *bytes = g_bytes_new(source, strlen(source));
    webkit_user_content_filter_store_save(store, identifier, bytes, NULL, swift_openui_wk_filter_saved, items);
    g_bytes_unref(bytes);
}

static inline void swift_openui_wk_session_use_proxy(
    WebKitNetworkSession *session, const char *uri, const char *const *ignore_hosts
) {
    WebKitNetworkProxySettings *settings = webkit_network_proxy_settings_new(uri, ignore_hosts);
    webkit_network_session_set_proxy_settings(session, WEBKIT_NETWORK_PROXY_MODE_CUSTOM, settings);
    webkit_network_proxy_settings_free(settings);
}

static inline void swift_openui_wk_session_use_system_proxy(WebKitNetworkSession *session) {
    webkit_network_session_set_proxy_settings(session, WEBKIT_NETWORK_PROXY_MODE_DEFAULT, NULL);
}
