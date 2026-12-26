const guideTitles: Record<string, { en: string; zh: string }> = {
  building: {
    en: 'Build SwiftUI apps for Windows, Linux, Wasm, Android, and HarmonyOS',
    zh: '为 Windows、Linux、Wasm、Android 和 HarmonyOS 构建 SwiftUI 应用',
  },
  architecture: {
    en: 'CrossSwift runtime, backends, and module architecture',
    zh: 'CrossSwift 运行时、平台后端与模块架构',
  },
  compatibility: {
    en: 'SwiftUI, AppKit, UIKit, and Apple framework API compatibility',
    zh: 'SwiftUI、AppKit、UIKit 与 Apple 框架 API 兼容性',
  },
  divergences: {
    en: 'Known divergences from Apple SwiftUI',
    zh: '与 Apple SwiftUI 的已知差异',
  },
  android: {
    en: 'Android Jetpack Compose backend and JNI bridge',
    zh: 'Android Jetpack Compose 后端与 JNI 桥接',
  },
  swiftcompose: {
    en: 'SwiftCompose: native Android Material 3 UI in Swift',
    zh: 'SwiftCompose：用 Swift 编写原生 Android Material 3 界面',
  },
  swiftarkui: {
    en: 'SwiftArkUI: native HarmonyOS ArkUI screens in Swift',
    zh: 'SwiftArkUI：用 Swift 编写原生鸿蒙 ArkUI 界面',
  },
  skills: {
    en: 'Coding agent skills for CrossSwift and crossxcodebuild',
    zh: '面向编码智能体的 CrossSwift 与 crossxcodebuild 技能',
  },
}

export function docsSearchTitle(slug: string, locale: string, title: string) {
  if (locale !== 'en' && locale !== 'zh') return title
  return guideTitles[slug]?.[locale] ?? title
}
