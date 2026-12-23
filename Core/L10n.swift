import Foundation

enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case zhHans = "zh-Hans"
    case en = "en"

    var displayName: String {
        switch self {
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

enum L10n {
    static func t(_ key: String, lang: AppLanguage) -> String {
        if lang == .en {
            return en[key] ?? key
        }
        return zh[key] ?? key
    }

    private static let zh: [String: String] = [
        "app.title": "我的随身听",
        "btn.shelf": "带架",
        "btn.tracks": "曲目",
        "btn.settings": "设置",
        "btn.close": "关闭",
        "btn.done": "完成",
        "btn.cancel": "取消",
        "btn.save": "保存",
        "btn.retry": "重试",
        "btn.eject": "退带",
        "btn.import": "导入专辑",
        "btn.jam": "模拟卡带",
        "btn.wind_auto": "一键卷回磁带",
        "key.rew": "倒带",
        "key.play": "播放",
        "key.pause": "暂停",
        "key.stop": "停止",
        "key.fwd": "快进",
        "key.eject": "退带",
        "status.empty": "空仓 · 请从带架选带",
        "status.loading": "装带中…",
        "status.failed": "音源不可读",
        "status.ready": "READY · 按播放开始",
        "status.ready_end": "已到带尾 · 按播放重听",
        "status.starting": "启动走带…",
        "status.playing": "PLAY",
        "status.paused": "PAUSE",
        "status.preview": "快卷预览中…",
        "status.seeking": "定位中…",
        "status.jammed": "磁带散带卡住 · 请画圈卷回或点击一键卷回",
        "track.empty": "未装入磁带",
        "track.loading": "准备中…",
        "shelf.title": "我的磁带",
        "shelf.search": "搜索专辑或曲目",
        "shelf.carousel": "轮播",
        "shelf.list": "列表",
        "shelf.source.local": "本地磁带",
        "shelf.source.mock_am": "Apple Music (模拟)",
        "shelf.source.am": "Apple Music",
        "settings.title": "设置",
        "settings.theme": "机身主题",
        "settings.language": "界面语言",
        "settings.effects": "拟真与无障碍开关",
        "settings.reflection": "姿态动态反光",
        "settings.sfx": "机械按键音效（独立于音乐音量）",
        "settings.static_noise": "复古静态底噪（仅本地/模拟）",
        "settings.tape_dsp": "模拟磁带音色 DSP（仅本地）",
        "settings.haptics": "机械触觉反馈",
        "settings.aniso": "各向异性 GGX 拉丝高光",
        "settings.skip_anim": "跳过长装带动画",
        "settings.foldable": "折叠形态模拟（Foldable）",
        "settings.apple_music": "Apple Music 音源模式",
        "theme.t01": "T-01 经典银铝",
        "theme.b02": "B-02 复古蓝银",
        "theme.c03": "C-03 透明探索"
    ]

    private static let en: [String: String] = [
        "app.title": "Cassette Deck",
        "btn.shelf": "Shelf",
        "btn.tracks": "Tracks",
        "btn.settings": "Settings",
        "btn.close": "Close",
        "btn.done": "Done",
        "btn.cancel": "Cancel",
        "btn.save": "Save",
        "btn.retry": "Retry",
        "btn.eject": "Eject",
        "btn.import": "Import Album",
        "btn.jam": "Simulate Jam",
        "btn.wind_auto": "Auto-Wind Tape",
        "key.rew": "REW",
        "key.play": "PLAY",
        "key.pause": "PAUSE",
        "key.stop": "STOP",
        "key.fwd": "FWD",
        "key.eject": "EJECT",
        "status.empty": "EMPTY · Pick a tape from Shelf",
        "status.loading": "LOADING…",
        "status.failed": "AUDIO UNAVAILABLE",
        "status.ready": "READY · Press PLAY",
        "status.ready_end": "END OF TAPE · Press PLAY to replay",
        "status.starting": "STARTING…",
        "status.playing": "PLAY",
        "status.paused": "PAUSE",
        "status.preview": "SCRUBBING…",
        "status.seeking": "SEEKING…",
        "status.jammed": "TAPE JAMMED · Wind reel in circles or tap Auto-Wind",
        "track.empty": "No Tape Inserted",
        "track.loading": "Preparing…",
        "shelf.title": "Tape Shelf",
        "shelf.search": "Search albums or tracks",
        "shelf.carousel": "Carousel",
        "shelf.list": "List",
        "shelf.source.local": "Local",
        "shelf.source.mock_am": "Apple Music (Mock)",
        "shelf.source.am": "Apple Music",
        "settings.title": "Settings",
        "settings.theme": "Chassis Theme",
        "settings.language": "Language",
        "settings.effects": "Realism & Accessibility",
        "settings.reflection": "Attitude Reflections",
        "settings.sfx": "Mechanical SFX (Independent Volume)",
        "settings.static_noise": "Tape Static Noise (Local/Mock only)",
        "settings.tape_dsp": "Analog Tape DSP (Local only)",
        "settings.haptics": "Mechanical Haptics",
        "settings.aniso": "Anisotropic GGX Brushed Metal",
        "settings.skip_anim": "Skip Long Load Animations",
        "settings.foldable": "Foldable Form-Factor Simulator",
        "settings.apple_music": "Apple Music Source Mode",
        "theme.t01": "T-01 Classic Silver",
        "theme.b02": "B-02 Retro Blue-Silver",
        "theme.c03": "C-03 Transparent"
    ]
}
