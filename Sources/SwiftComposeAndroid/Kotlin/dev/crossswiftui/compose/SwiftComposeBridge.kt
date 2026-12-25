package dev.crossswiftui.compose

object SwiftComposeBridge {
    @JvmStatic
    external fun nativeSchemaJson(handle: Long): String

    @JvmStatic
    external fun nativeValidateHandshake(handle: Long, hostSchemaJson: String): String?

    @JvmStatic
    external fun nativeRender(handle: Long, forceFull: Boolean): String

    @JvmStatic
    external fun nativeDispatchEvent(handle: Long, eventJson: String): String

    @JvmStatic
    external fun nativeBeginNewSessionEpoch(handle: Long): String

    @JvmStatic
    external fun nativeDestroy(handle: Long)
}
