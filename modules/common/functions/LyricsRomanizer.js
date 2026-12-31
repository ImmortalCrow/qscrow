.pragma library

// Zero-dependency phonetic romanizer for synced lyrics:
// Supports Korean Hangul (algorithmic Revised Romanization), Japanese Hiragana & Katakana (Hepburn),
// Arabic, Cyrillic (Russian/Ukrainian/etc.), and Greek.
// Returns "" for lines that are already Latin so English lyrics never duplicate.

var HANGUL_LEAD = ["g","kk","n","d","tt","r","m","b","pp","s","ss","","j","jj","ch","k","t","p","h"];
var HANGUL_VOWEL = ["a","ae","ya","yae","eo","e","yeo","ye","o","wa","wae","oe","yo","u","wo","we","wi","yu","eu","ui","i"];
var HANGUL_TAIL = ["","k","k","k","n","n","n","t","l","l","l","l","l","l","l","l","m","p","p","t","t","ng","t","t","k","t","p","t"];

var KANA_DIGRAPHS = {
    "きゃ":"kya","きゅ":"kyu","きょ":"kyo","しゃ":"sha","しゅ":"shu","しょ":"sho",
    "ちゃ":"cha","ちゅ":"chu","ちょ":"cho","にゃ":"nya","にゅ":"nyu","にょ":"nyo",
    "ひゃ":"hya","ひゅ":"hyu","ひょ":"hyo","みゃ":"mya","みゅ":"myu","みょ":"myo",
    "りゃ":"rya","りゅ":"ryu","りょ":"ryo","ぎゃ":"gya","ぎゅ":"gyu","ぎょ":"gyo",
    "じゃ":"ja","じゅ":"ju","じょ":"jo","びゃ":"bya","びゅ":"byu","びょ":"byo",
    "ぴゃ":"pya","ぴゅ":"pyu","ぴょ":"pyo",
    "ふぁ":"fa","ふぃ":"fi","ふぇ":"fe","ふぉ":"fo","てぃ":"ti","でぃ":"di",
    "キャ":"kya","キュ":"kyu","キョ":"kyo","シャ":"sha","シュ":"shu","ショ":"sho",
    "チャ":"cha","チュ":"chu","チョ":"cho","ニャ":"nya","ニュ":"nyu","ニョ":"nyo",
    "ヒャ":"hya","ヒュ":"hyu","ヒョ":"hyo","ミャ":"mya","ミュ":"myu","ミョ":"myo",
    "リャ":"rya","リュ":"ryu","リョ":"ryo","ギャ":"gya","ギュ":"gyu","ギョ":"gyo",
    "ジャ":"ja","ジュ":"ju","ジョ":"jo","ビャ":"bya","ビュ":"byu","ビョ":"byo",
    "ピャ":"pya","ピュ":"pyu","ピョ":"pyo",
    "ファ":"fa","フィ":"fi","フェ":"fe","フォ":"fo","ティ":"ti","ディ":"di",
    "ヴァ":"va","ヴィ":"vi","ヴェ":"ve","ヴォ":"vo"
};

var KANA_SINGLE = {
    "あ":"a","い":"i","う":"u","え":"e","お":"o",
    "か":"ka","き":"ki","く":"ku","け":"ke","こ":"ko",
    "さ":"sa","し":"shi","す":"su","せ":"se","そ":"so",
    "た":"ta","ち":"chi","つ":"tsu","て":"te","と":"to",
    "な":"na","に":"ni","ぬ":"nu","ね":"ne","の":"no",
    "は":"ha","ひ":"hi","ふ":"fu","へ":"he","ほ":"ho",
    "ま":"ma","み":"mi","む":"mu","め":"me","も":"mo",
    "や":"ya","ゆ":"yu","よ":"yo",
    "ら":"ra","り":"ri","る":"ru","れ":"re","ろ":"ro",
    "わ":"wa","を":"wo","ん":"n",
    "が":"ga","ぎ":"gi","ぐ":"gu","げ":"ge","ご":"go",
    "ざ":"za","じ":"ji","ず":"zu","ぜ":"ze","ぞ":"zo",
    "だ":"da","ぢ":"ji","づ":"zu","de":"de","で":"de","ど":"do",
    "ば":"ba","び":"bi","ぶ":"bu","べ":"be","ぼ":"bo",
    "ぱ":"pa","ぴ":"pi","ぷ":"pu","ぺ":"pe","ぽ":"po",
    "ぁ":"a","ぃ":"i","ぅ":"u","ぇ":"e","ぉ":"o","ゃ":"ya","ゅ":"yu","ょ":"yo",
    "ア":"a","イ":"i","ウ":"u","エ":"e","オ":"o",
    "カ":"ka","キ":"ki","ク":"ku","ケ":"ke","コ":"ko",
    "サ":"sa","シ":"shi","ス":"su","セ":"se","ソ":"so",
    "タ":"ta","チ":"chi","ツ":"tsu","テ":"te","ト":"to",
    "ナ":"na","ニ":"ni","ヌ":"nu","ネ":"ne","ノ":"no",
    "ハ":"ha","ヒ":"hi","フ":"fu","ヘ":"he","ホ":"ho",
    "マ":"ma","ミ":"mi","ム":"mu","メ":"me","モ":"mo",
    "ヤ":"ya","ユ":"yu","ヨ":"yo",
    "ラ":"ra","リ":"ri","ル":"ru","レ":"re","ロ":"ro",
    "ワ":"wa","ヲ":"wo","ン":"n",
    "ガ":"ga","ギ":"gi","グ":"gu","ゲ":"ge","ゴ":"go",
    "ザ":"za","ジ":"ji","ズ":"zu","ゼ":"ze","ゾ":"zo",
    "ダ":"da","ヂ":"ji","ヅ":"zu","デ":"de","ド":"do",
    "バ":"ba","ビ":"bi","ブ":"bu","ベ":"be","ボ":"bo",
    "パ":"pa","ピ":"pi","プ":"pu","ペ":"pe","ポ":"po",
    "ァ":"a","ィ":"i","ゥ":"u","ェ":"e","ォ":"o","ャ":"ya","ュ":"yu","ョ":"yo","ヴ":"vu"
};

var CYRILLIC = {
    "а":"a","б":"b","в":"v","г":"g","д":"d","е":"e","ё":"yo","ж":"zh","з":"z","и":"i","й":"y",
    "к":"k","л":"l","м":"m","н":"n","о":"o","п":"p","р":"r","с":"s","т":"t","у":"u","ф":"f",
    "х":"kh","ц":"ts","ч":"ch","ш":"sh","щ":"shch","ъ":"","ы":"y","ь":"","э":"e","ю":"yu","я":"ya",
    "і":"i","ї":"yi","є":"ye","ґ":"g"
};

var ARABIC = {
    "ا":"a","أ":"a","إ":"i","آ":"aa","ب":"b","ت":"t","ث":"th","ج":"j","ح":"h","خ":"kh",
    "د":"d","ذ":"dh","ر":"r","ز":"z","س":"s","ش":"sh","ص":"s","ض":"d","ط":"t","ظ":"z",
    "ع":"'","غ":"gh","ف":"f","ق":"q","ك":"k","ل":"l","م":"m","ن":"n","ه":"h","ة":"a",
    "و":"w","ؤ":"u","ي":"y","ى":"a","ئ":"i","ء":"'",
    "\u064e":"a","\u064f":"u","\u0650":"i","\u064b":"an","\u064c":"un","\u064d":"in","\u0651":"","\u0652":""
};

var GREEK = {
    "α":"a","ά":"a","β":"v","γ":"g","δ":"d","ε":"e","έ":"e","ζ":"z","η":"i","ή":"i","θ":"th",
    "ι":"i","ί":"i","κ":"k","λ":"l","μ":"m","ν":"n","ξ":"x","ο":"o","ό":"o","π":"p","ρ":"r",
    "σ":"s","ς":"s","τ":"t","υ":"y","ύ":"y","φ":"f","χ":"ch","ψ":"ps","ω":"o","ώ":"o"
};

function hasSupportedNonLatin(text) {
    for (var i = 0; i < text.length; i++) {
        var c = text.charCodeAt(i);
        // Hangul, Hiragana/Katakana, Cyrillic, Arabic, Greek
        if ((c >= 0xAC00 && c <= 0xD7A3) ||
            (c >= 0x3040 && c <= 0x30FF) ||
            (c >= 0x0400 && c <= 0x04FF) ||
            (c >= 0x0600 && c <= 0x06FF) ||
            (c >= 0x0370 && c <= 0x03FF)) {
            return true;
        }
    }
    return false;
}

function romanize(line) {
    if (!line || typeof line !== "string") return "";
    if (!hasSupportedNonLatin(line)) return "";

    var out = "";
    var len = line.length;
    var i = 0;
    while (i < len) {
        var ch = line.charAt(i);
        var code = line.charCodeAt(i);

        // Korean Hangul syllable decomposition
        if (code >= 0xAC00 && code <= 0xD7A3) {
            var sIdx = code - 0xAC00;
            var lIdx = Math.floor(sIdx / 588);
            var vIdx = Math.floor((sIdx % 588) / 28);
            var tIdx = sIdx % 28;
            out += HANGUL_LEAD[lIdx] + HANGUL_VOWEL[vIdx] + HANGUL_TAIL[tIdx];
            i++;
            continue;
        }

        // Japanese sokuon (small tsu doubles next consonant)
        if (ch === "っ" || ch === "ッ") {
            if (i + 1 < len) {
                var nextPair = line.substr(i + 1, 2);
                var nextRom = KANA_DIGRAPHS[nextPair] || KANA_SINGLE[line.charAt(i + 1)] || "";
                if (nextRom.length > 0 && "aeiou".indexOf(nextRom.charAt(0)) === -1) {
                    out += nextRom.charAt(0);
                }
            }
            i++;
            continue;
        }

        // Katakana long vowel mark
        if (ch === "ー") {
            if (out.length > 0) {
                var lastCh = out.charAt(out.length - 1);
                if ("aeiou".indexOf(lastCh) !== -1) out += lastCh;
            }
            i++;
            continue;
        }

        // Japanese Kana digraphs
        if (i + 1 < len) {
            var pair = line.substr(i, 2);
            if (KANA_DIGRAPHS[pair] !== undefined) {
                out += KANA_DIGRAPHS[pair];
                i += 2;
                continue;
            }
        }

        // Single Kana
        if (KANA_SINGLE[ch] !== undefined) {
            out += KANA_SINGLE[ch];
            i++;
            continue;
        }

        // Arabic
        if (ARABIC[ch] !== undefined) {
            out += ARABIC[ch];
            i++;
            continue;
        }

        // Cyrillic / Greek (preserve case)
        var lower = ch.toLowerCase();
        var mapped = CYRILLIC[lower] !== undefined ? CYRILLIC[lower] : GREEK[lower];
        if (mapped !== undefined) {
            if (ch !== lower && mapped.length > 0) {
                out += mapped.charAt(0).toUpperCase() + mapped.slice(1);
            } else {
                out += mapped;
            }
            i++;
            continue;
        }

        out += ch;
        i++;
    }

    var trimmed = out.replace(/\s+/g, " ").trim();
    return (trimmed.length > 0 && trimmed !== line.trim()) ? trimmed : "";
}
