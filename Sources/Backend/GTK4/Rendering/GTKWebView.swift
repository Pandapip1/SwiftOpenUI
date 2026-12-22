import CGTK
import SwiftOpenUICore
@_spi(SwiftOpenUIBackend) import WebKit

extension WebView: GTKRenderable {
    public func gtkCreateWidget() -> OpaquePointer {
        let widget = UnsafeMutablePointer<GtkWidget>(page._webView._gtkWidget)
        if gtk_widget_get_parent(widget) != nil { gtk_widget_unparent(widget) }
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 1)
        return OpaquePointer(widget)
    }
}
