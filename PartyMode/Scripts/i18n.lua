local State = require("state")

local I18n = {}

I18n.DEFAULT_LANGUAGE = "zh"

-- Every language must use the same format specifiers in the same order.
local STRINGS = {
    zh = {
        toggle_on    = "娱乐模式 [已开启]",
        toggle_off   = "娱乐模式 [已关闭]",
        ready        = "「 娱乐模式已就绪：上限 %d 杯 (%g度 %gml) | 当前酒水：%g度 %gml | 按 [F5] 重载 」",
        round_win    = "「 已灌倒恶魔 %d/%d 轮 · 恶魔已重新满杯 」",
        final_win    = "「 恭喜通关娱乐模式！已连灌恶魔 %d/%d 轮 」",
        party_over   = "「 娱乐局已结束 · 原始存档已恢复 」",
        panic_notice = "「 已恢复原始存档并禁用娱乐模式 」",
    },
    en = {
        toggle_on    = "Party Mode [ON]",
        toggle_off   = "Party Mode [OFF]",
        ready        = "[ Party Mode ready: limit %d cups (%g%% %gml) | Current drink: %g%% %gml | Press [F5] to reload ]",
        round_win    = "[ Demon knocked out %d/%d rounds · Demon's cup refilled ]",
        final_win    = "[ Party Mode cleared! Demon knocked out %d/%d rounds in a row ]",
        party_over   = "[ Party over · Original save data restored ]",
        panic_notice = "[ Original save data restored and Party Mode disabled ]",
    },
    ja = {
        toggle_on    = "エンタメモード [オン]",
        toggle_off   = "エンタメモード [オフ]",
        ready        = "「 エンタメモード準備完了：上限 %d 杯 (%g度 %gml) | 現在のお酒：%g度 %gml | [F5] で再読み込み 」",
        round_win    = "「 悪魔を酔いつぶした %d/%d ラウンド · 悪魔の酔いがリセットされた 」",
        final_win    = "「 エンタメモードクリアおめでとう！悪魔を %d/%d ラウンド連続で酔いつぶした 」",
        party_over   = "「 エンタメモード終了 · 元のセーブデータを復元しました 」",
        panic_notice = "「 元のセーブデータを復元し、エンタメモードを無効にしました 」",
    },
}

local ALIASES = {
    zh = "zh", cn = "zh", ["zh-cn"] = "zh", ["zh_cn"] = "zh", ["zh-hans"] = "zh", chinese = "zh",
    en = "en", ["en-us"] = "en", ["en_us"] = "en", english = "en",
    ja = "ja", jp = "ja", ["ja-jp"] = "ja", ["ja_jp"] = "ja", japanese = "ja",
}

-- Returns the canonical language code, or nil if the value is not recognised.
function I18n.Normalize(lang)
    if type(lang) ~= "string" then return nil end
    return ALIASES[lang:lower():gsub("^%s+", ""):gsub("%s+$", "")]
end

function I18n.T(key, ...)
    local lang = I18n.Normalize(State.Config and State.Config.language) or I18n.DEFAULT_LANGUAGE
    local tmpl = STRINGS[lang][key] or STRINGS[I18n.DEFAULT_LANGUAGE][key] or key
    if select("#", ...) > 0 then
        local ok, s = pcall(string.format, tmpl, ...)
        if ok then return s end
    end
    return tmpl
end

return I18n
