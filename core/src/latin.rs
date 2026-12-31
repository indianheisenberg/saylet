//! Hindi and Marathi (Devanagari) in the Latin letters people type: "main theek hoon", "meeting kal hai".
//! Rules for the spelling of any word, a list of common words that people write in their own way, and a list of
//! English words that are common in Hindi.

use std::collections::HashMap;
use std::sync::OnceLock;

pub fn applies(lang: &str) -> bool {
    matches!(lang, "hi" | "mr")
}

const VIRAMA: char = '्';
const NUKTA: char = '़';

fn devanagari(c: char) -> bool {
    matches!(c, '\u{900}'..='\u{963}' | '\u{970}'..='\u{97F}' | '\u{200C}' | '\u{200D}')
}

pub fn write(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut word = String::new();
    for c in text.chars().chain(['\0']) {
        if devanagari(c) {
            word.push(c);
            continue;
        }
        if !word.is_empty() {
            out.push_str(&convert(&word));
            word.clear();
        }
        match c {
            '\0' => {}
            '।' | '॥' => {
                // some write a space before it
                out.truncate(out.trim_end_matches(' ').len());
                out.push('.');
            }
            '०'..='९' => out.push(char::from(b'0' + (c as u32 - '०' as u32) as u8)),
            c => out.push(c),
        }
    }
    sentences(&out)
}

/// A capital at the start of each sentence.
fn sentences(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut start = true;
    let mut prev = ' ';
    for c in s.chars() {
        if start && c.is_alphanumeric() {
            out.extend(c.to_uppercase());
            start = false;
        } else {
            out.push(c);
        }
        if c == '\n' || (c == ' ' && matches!(prev, '.' | '?' | '!')) {
            start = true;
        }
        prev = c;
    }
    out
}

/// One spelling for the ways a letter is written: nukta letters as two characters, no joiners.
fn normal(w: &str) -> String {
    let mut o = String::new();
    for c in w.chars() {
        let base = match c {
            '\u{958}' => 'क',
            '\u{959}' => 'ख',
            '\u{95A}' => 'ग',
            '\u{95B}' => 'ज',
            '\u{95C}' => 'ड',
            '\u{95D}' => 'ढ',
            '\u{95E}' => 'फ',
            '\u{95F}' => 'य',
            '\u{200C}' | '\u{200D}' => continue,
            c => {
                o.push(c);
                continue;
            }
        };
        o.push(base);
        o.push(NUKTA);
    }
    o
}

/// The key of a word whose spelling varies: long and short vowels, nasals and nuktas count as the same.
fn loose(w: &str) -> String {
    let c: Vec<char> = w.chars().filter(|c| *c != NUKTA).collect();
    let mut o = String::new();
    let mut i = 0;
    while i < c.len() {
        if matches!(c[i], 'न' | 'म' | 'ण' | 'ङ' | 'ञ') && c.get(i + 1) == Some(&VIRAMA) && c.get(i + 2).is_some_and(|n| !matches!(n, 'न' | 'म' | 'य' | 'र' | 'व' | 'ह')) {
            o.push('ं');
            i += 2;
            continue;
        }
        o.push(match c[i] {
            'ी' => 'ि',
            'ू' => 'ु',
            'ई' => 'इ',
            'ऊ' => 'उ',
            'ॉ' => 'ा',
            'ऑ' => 'आ',
            'ै' | 'ॅ' => 'े',
            'ऐ' | 'ऍ' => 'ए',
            'ँ' => 'ं',
            c => c,
        });
        i += 1;
    }
    o
}

fn table(s: &'static str, key: fn(&str) -> String) -> HashMap<String, &'static str> {
    let mut it = s.split_whitespace();
    let mut m = HashMap::new();
    while let (Some(a), Some(b)) = (it.next(), it.next()) {
        m.insert(key(&normal(a)), b);
    }
    m
}

fn convert(word: &str) -> String {
    static WORDS: OnceLock<HashMap<String, &str>> = OnceLock::new();
    static ENGLISH: OnceLock<HashMap<String, &str>> = OnceLock::new();
    let w = normal(word);
    if let Some(s) = WORDS.get_or_init(|| table(COMMON, str::to_string)).get(&w) {
        return s.to_string();
    }
    // "ismein", "unmein"
    if let Some(stem) = w.strip_suffix("में").filter(|s| ["इस", "उस", "इन", "उन", "जिस", "जिन", "किस", "किन", "तुम", "हम", "आप", "सब"].contains(s)) {
        return convert(stem) + "mein";
    }
    if let Some(s) = ENGLISH.get_or_init(|| table(LOANS, loose)).get(&loose(&w)) {
        return s.replace('_', " ");
    }
    spell(&w)
}

fn consonant(c: char, nukta: bool) -> Option<&'static str> {
    Some(match (c, nukta) {
        ('क', true) => "q",
        ('ज', true) => "z",
        ('ग', true) => "gh",
        ('क', _) => "k",
        ('ख', _) => "kh",
        ('ग', _) => "g",
        ('घ', _) => "gh",
        ('च', _) => "ch",
        ('छ', _) => "chh",
        ('ज', _) => "j",
        ('झ', _) => "jh",
        ('ट' | 'त', _) => "t",
        ('ठ' | 'थ', _) => "th",
        ('ड' | 'द', _) => "d",
        ('ढ' | 'ध', _) => "dh",
        ('ङ' | 'ञ' | 'ण' | 'न' | 'ऩ', _) => "n",
        ('प', _) => "p",
        ('फ', _) => "f",
        ('ब', _) => "b",
        ('भ', _) => "bh",
        ('म', _) => "m",
        ('य', _) => "y",
        ('र' | 'ऱ', _) => "r",
        ('ल' | 'ळ', _) => "l",
        ('व', _) => "v",
        ('श' | 'ष', _) => "sh",
        ('स', _) => "s",
        ('ह', _) => "h",
        _ => return None,
    })
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum V {
    /// The unwritten a.
    Schwa,
    A,
    Aa,
    I,
    Ii,
    U,
    Uu,
    Ri,
    E,
    Ai,
    O,
    Au,
}

fn vowel(c: char) -> Option<V> {
    Some(match c {
        'अ' => V::A,
        'आ' | 'ा' => V::Aa,
        'इ' | 'ि' => V::I,
        'ई' | 'ी' => V::Ii,
        'उ' | 'ु' => V::U,
        'ऊ' | 'ू' => V::Uu,
        'ऋ' | 'ृ' => V::Ri,
        'ए' | 'े' | 'ऍ' | 'ॅ' | 'ऎ' | 'ॆ' => V::E,
        'ऐ' | 'ै' => V::Ai,
        'ओ' | 'ो' | 'ऑ' | 'ॉ' | 'ऒ' | 'ॊ' => V::O,
        'औ' | 'ौ' => V::Au,
        _ => return None,
    })
}

/// Consonants that are said together, the vowel after them, and whether it is nasal.
struct Syllable {
    onset: Vec<&'static str>,
    vowel: Option<V>,
    nasal: bool,
}

fn syllables(w: &str) -> Vec<Syllable> {
    let c: Vec<char> = w.chars().collect();
    let mut v: Vec<Syllable> = Vec::new();
    let mut i = 0;
    while i < c.len() {
        let nukta = c.get(i + 1) == Some(&NUKTA);
        if let Some(s) = consonant(c[i], nukta) {
            i += 1 + nukta as usize;
            let joined = v.last().is_some_and(|l| l.vowel.is_none());
            if !joined {
                v.push(Syllable { onset: Vec::new(), vowel: None, nasal: false });
            }
            let last = v.last_mut().unwrap();
            last.onset.push(s);
            if c.get(i) == Some(&VIRAMA) {
                i += 1;
            } else if let Some(x) = c.get(i).filter(|x| !matches!(**x, 'अ'..='औ')).and_then(|x| vowel(*x)) {
                last.vowel = Some(x);
                i += 1;
            } else {
                last.vowel = Some(V::Schwa);
            }
            continue;
        }
        if let Some(x) = vowel(c[i]) {
            v.push(Syllable { onset: Vec::new(), vowel: Some(x), nasal: false });
        } else if matches!(c[i], 'ं' | 'ँ') {
            if let Some(l) = v.last_mut() {
                l.nasal = true;
            }
        }
        i += 1;
    }
    v
}

/// Where फ is the Hindi ph; elsewhere it is nearly always an f whose dot was left out.
const PH: &[&str] = &["फल", "फूल", "फेंक", "फैल", "फट", "फंस", "फँस", "फाड़", "फोड़", "फिसल", "फुल", "फूट", "फूँक", "फूंक"];

fn spell(w: &str) -> String {
    let mut s = syllables(w);
    if PH.iter().any(|p| w.starts_with(&normal(p))) {
        s[0].onset[0] = "ph";
    }
    let n = s.len();
    // the a that is written but not said: at the end, and between a syllable that ends in a vowel and one that has
    // its own ("karna", not "karana")
    if n > 1 {
        let l = &mut s[n - 1];
        let kept = l.onset.len() > 1 && matches!(l.onset.last(), Some(&"y" | &"r" | &"v"));
        if l.vowel == Some(V::Schwa) && !kept && !l.nasal {
            l.vowel = None;
        }
    }
    for i in (1..n.saturating_sub(1)).rev() {
        let next = &s[i + 1];
        if s[i].vowel == Some(V::Schwa) && !s[i].nasal && s[i].onset.len() == 1 && next.vowel.is_some() && next.onset.len() == 1 && s[i - 1].vowel.is_some() {
            s[i].vowel = None;
        }
    }
    let single = s.iter().filter(|x| x.vowel.is_some()).count() == 1;
    let mut o = String::new();
    for i in 0..n {
        let next = s.get(i + 1);
        let onset = s[i].onset.concat();
        let onset = match onset.as_str() {
            "chchh" => "chh".into(),
            "jn" => "gy".into(),
            "v" if i == 0 && matches!(s[i].vowel, Some(V::Aa | V::O)) => "w".into(),
            // "swagat", "dwara"
            _ if s[i].onset.len() > 1 && !matches!(s[i].onset[0], "r" | "v") && s[i].onset.last() == Some(&"v") => format!("{}w", s[i].onset[..s[i].onset.len() - 1].concat()),
            _ => onset,
        };
        o.push_str(&onset);
        // long vowels are written long only where a short word would be misread: "kaam", "theek", "door"
        let closed = single && (next.is_some() || s[i].nasal);
        // "kehna", "reh", "sheher"
        let before_h = next.is_some_and(|x| x.onset == ["h"] && (x.vowel.is_none()) && (single || i + 2 < n));
        let Some(v) = s[i].vowel else { continue };
        // "jayega", "naye"
        if v == V::E && s[i].onset.is_empty() && i > 0 && matches!(s[i - 1].vowel, Some(V::Schwa | V::Aa | V::I)) {
            o.push('y');
        }
        o.push_str(match v {
            V::Schwa if before_h && !s[i].onset.is_empty() => "e",
            V::Schwa | V::A => "a",
            V::Aa if closed || (i == 0 && s[i].onset.is_empty()) => "aa",
            V::Aa => "a",
            V::Ii if closed => "ee",
            V::I | V::Ii => "i",
            V::Uu if closed => "oo",
            V::U | V::Uu => "u",
            V::Ri => "ri",
            V::E => "e",
            V::Ai => "ai",
            V::O => "o",
            V::Au => "au",
        });
        if s[i].nasal {
            let labial = next.is_some_and(|x| matches!(x.onset.first(), Some(&"p" | &"ph" | &"b" | &"bh" | &"m")));
            o.push(if labial { 'm' } else { 'n' });
        }
    }
    o
}

/// Words that people don't write as the rules would.
const COMMON: &str = "
मैंने maine हम hum हमने humne हमको humko हमसे humse हमें humein कुछ kuch इसलिए isliye इसलिये isliye चाय chai गाँव gaon गांव gaon उम्र umar पाँच paanch
सारी saari टिम tim हवा hawa जवाब jawab सवाल sawal दीवार deewar बकवास bakwas दरवाजा darwaza दरवाज़ा darwaza बेवकूफ bewakoof बेवकूफ़ bewakoof
मजाक mazaak मज़ाक mazaak मजबूत mazboot मज़बूत mazboot तेज tez तेज़ tez ज़िंदा zinda जिंदा zinda ज़मीन zameen ज़ोर zor जोर zor कमजोर kamzor कमज़ोर kamzor
मैं main में mein है hai हैं hain हूँ hoon हूं hoon हुँ hoon नहीं nahi नही nahi ना na न na यह yeh ये ye वह woh वो woh वे ve
क्या kya क्यों kyun क्यूँ kyun क्यूं kyun क्योंकि kyunki कि ki की ki के ke का ka को ko से se पर par और aur तो toh भी bhi ही hi
हाँ haan हां haan जी ji यहाँ yahan यहां yahan वहाँ wahan वहां wahan कहाँ kahan कहां kahan जहाँ jahan जहां jahan
कहीं kahin यहीं yahin वहीं wahin यही yahi वही wahi तुम्हें tumhe उन्हें unhe इन्हें inhe मुझे mujhe
तुम्हारा tumhara तुम्हारी tumhari तुम्हारे tumhare उन्होंने unhone इन्होंने inhone जिन्होंने jinhone जिन्हें jinhe
अच्छा achha अच्छी achhi अच्छे achhe बहुत bahut ज़्यादा zyada ज्यादा zyada थोड़ा thoda थोड़ी thodi थोड़े thode
गई gayi गयी gayi गए gaye गये gaye आई aayi आए aaye आये aaye हुआ hua हुई hui हुए hue लिए liye लिये liye दिए diye किए kiye
चाहिए chahiye चाहिये chahiye कीजिए kijiye दीजिए dijiye लीजिए lijiye जाइए jaiye आइए aaiye बताइए bataiye
पीछे peeche नीचे neeche ऊपर upar बीच beech सीधा seedha पूरा poora पूरी poori पूरे poore दूसरा doosra दूसरी doosri दूसरे doosre
एक ek दो do छह chhe छः chhe सौ sau हज़ार hazaar हजार hazaar लाख lakh करोड़ crore
वाला wala वाली wali वाले wale वापस wapas वक्त waqt वक़्त waqt वजह wajah विश्वास vishwas ज़रूर zaroor जरूर zaroor
ज़रूरत zaroorat जरूरत zaroorat ज़रूरी zaroori जरूरी zaroori ज़रा zara जरा zara ज़िंदगी zindagi जिंदगी zindagi ज़िन्दगी zindagi
बिल्कुल bilkul बिलकुल bilkul शुक्रिया shukriya धन्यवाद dhanyavaad नमस्ते namaste कृपया kripya दोस्त dost
माँ maa मां maa पापा papa भाई bhai दीदी didi बाज़ार bazaar बाजार bazaar ज़मीन zameen जमीन zameen
आप aap आपका aapka आपकी aapki आपके aapke आपको aapko आपने aapne आपसे aapse आज aaj आदमी aadmi आना aana आया aaya आओ aao आ aa
जा ja खा kha ला la था tha थे the थी thi पा pa हो ho तू tu जो jo सो so दे de ले le ने ne
सुबह subah जगह jagah तरह tarah शहर sheher पैसा paisa पैसे paise महीना mahina महीने mahine साल saal
हफ्ता hafta हफ़्ता hafta हफ्ते hafte सोमवार somvaar मंगलवार mangalvaar बुधवार budhvaar गुरुवार guruvaar शुक्रवार shukravaar शनिवार shanivaar रविवार ravivaar
फिर phir फ़िर phir सिर्फ sirf सिर्फ़ sirf तरफ taraf तरफ़ taraf साफ saaf साफ़ saaf माफ maaf माफ़ maaf माफी maafi माफ़ी maafi काफी kaafi काफ़ी kaafi
खुद khud ख़ुद khud बाद baad याद yaad आसान aasaan इंतजार intezaar इंतज़ार intezaar कोशिश koshish मुश्किल mushkil
मज़ा maza मजा maza चीज cheez चीज़ cheez चीजें cheezein चीज़ें cheezein रोज roz रोज़ roz आवाज aawaaz आवाज़ aawaaz
बातें baatein हिंदी hindi हिन्दी hindi भारत bharat दिल्ली dilli मुंबई mumbai
";

/// English words. Their Hindi spelling varies, so they are looked up by [`loose`]. `_` is a space.
const LOANS: &str = "
ड्राइव drive बॉस boss सेट set सीट seat बैग bag मास्टर master डॉलर dollar क्लिक click जिम gym इंजन engine हिट hit कवर cover शो show बम bomb लेडी lady मम्मी mummy
अमेरिका america मिशन mission प्राइस price ऑप्शन option मोड mode वर्क work वर्किंग working होम home ब्रेक break लंच lunch डिनर dinner ब्रेकफास्ट breakfast नोट note नोट्स notes
टॉपिक topic पॉइंट point क्वेश्चन question आंसर answer कॉपी copy पेस्ट paste कीबोर्ड keyboard वॉइस voice हिस्ट्री history फिनिश finish सपोर्ट support सेशन session
स्टोर store शॉप shop शॉपिंग shopping एजेंट agent कॉन्टैक्ट contact डिटेल detail डिटेल्स details इमेज image पिक्चर picture प्राइवेट private पब्लिक public
मीटिंग meeting मीटिंग्स meetings ऑफिस office फोन phone मोबाइल mobile कॉल call मैसेज message मेसेज message ईमेल email ई-मेल email मेल mail
कंप्यूटर computer लैपटॉप laptop स्क्रीन screen ऐप app एप app ऐप्स apps वेबसाइट website इंटरनेट internet ऑनलाइन online ऑफलाइन offline
वीडियो video विडियो video फोटो photo कैमरा camera फाइल file फोल्डर folder लिंक link पासवर्ड password अकाउंट account नंबर number नम्बर number
डाउनलोड download अपलोड upload अपडेट update इंस्टॉल install सॉफ्टवेयर software हार्डवेयर hardware सर्वर server डेटा data डाटा data कोड code बग bug
टेस्ट test टेस्टिंग testing डिजाइन design प्रोजेक्ट project प्रोडक्ट product टीम team मैनेजर manager क्लाइंट client कस्टमर customer यूजर user यूज़र्स users
कंपनी company बिजनेस business मार्केट market मार्केटिंग marketing सेल्स sales रिपोर्ट report प्रेजेंटेशन presentation डॉक्यूमेंट document
डेडलाइन deadline प्लान plan प्लानिंग planning प्रॉब्लम problem प्रोब्लम problem सॉल्यूशन solution इश्यू issue आइडिया idea फीडबैक feedback
फीचर feature फीचर्स features वर्जन version रिलीज release लॉन्च launch डैशबोर्ड dashboard पेज page बटन button कलर color साइज size
टाइम time मिनट minute मिनट्स minutes सेकंड second सेकेंड second वीक week वीकेंड weekend संडे sunday मंडे monday ट्यूजडे tuesday वेडनेसडे wednesday थर्सडे thursday फ्राइडे friday सैटरडे saturday
जनवरी january फरवरी february मार्च march अप्रैल april जुलाई july अगस्त august सितंबर september अक्टूबर october नवंबर november दिसंबर december
डॉक्टर doctor हॉस्पिटल hospital स्कूल school कॉलेज college यूनिवर्सिटी university क्लास class टीचर teacher स्टूडेंट student एग्जाम exam
बस bas ट्रेन train टैक्सी taxi कार car बाइक bike टिकट ticket फ्लाइट flight होटल hotel एयरपोर्ट airport स्टेशन station रोड road ट्रैफिक traffic
बैंक bank कार्ड card पेमेंट payment बिल bill रेंट rent लोन loan इंश्योरेंस insurance बजट budget डिस्काउंट discount ऑर्डर order डिलीवरी delivery
पुलिस police पार्टी party शर्ट shirt टेबल table चेक check बॉक्स box पार्क park गेम game मूवी movie फिल्म film म्यूजिक music टीवी tv न्यूज news रेडियो radio
ओके okay हैलो hello हेलो hello हाय hi थैंक्यू thank_you थैंक्स thanks सॉरी sorry प्लीज please बाय bye वेलकम welcome यस yes नो no सर sir मैडम madam
शेयर share सेंड send डिलीट delete सेव save ओपन open क्लोज close स्टार्ट start स्टॉप stop कैंसिल cancel कैंसल cancel कन्फर्म confirm बुक book बुकिंग booking
फ्री free बिजी busy बेस्ट best गुड good नाइस nice परफेक्ट perfect सिंपल simple ईजी easy फास्ट fast स्लो slow नॉर्मल normal स्पेशल special
लाइक like फॉलो follow पोस्ट post कमेंट comment ग्रुप group स्टेटस status सेटिंग setting सेटिंग्स settings नोटिफिकेशन notification
लाइन line स्टाइल style मॉडल model सिस्टम system प्रोसेस process ट्रेनिंग training इंटरव्यू interview सैलरी salary जॉब job लीव leave शिफ्ट shift
एड्रेस address पार्सल parcel गिफ्ट gift बर्थडे birthday हैप्पी happy कॉफी coffee पिज्जा pizza रेस्टोरेंट restaurant किचन kitchen
इंग्लिश english इंडिया india गूगल google फेसबुक facebook व्हाट्सएप whatsapp व्हाट्सऐप whatsapp यूट्यूब youtube इंस्टाग्राम instagram
एक्चुअली actually बेसिकली basically लेट late रेडी ready श्योर sure मतलब matlab ट्राई try चेंज change ऐड add फिक्स fix शेड्यूल schedule रिव्यू review
";

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn as_people_type() {
        for (hi, latin) in [
            ("मैं ठीक हूँ।", "Main theek hoon."),
            ("आप कैसे हैं? मुझे आपसे बात करनी है।", "Aap kaise hain? Mujhe aapse baat karni hai."),
            ("कल मीटिंग है, ऑफिस जाना है।", "Kal meeting hai, office jana hai."),
            ("मेरा नाम राहुल है और मैं दिल्ली में रहता हूं।", "Mera naam rahul hai aur main dilli mein rehta hoon."),
            ("क्या तुमने खाना खाया?", "Kya tumne khana khaya?"),
            ("उसने कहा कि वह नहीं आएगा।", "Usne kaha ki woh nahi aayega."),
            ("मुझे समझ नहीं आया", "Mujhe samajh nahi aaya"),
            ("वीडियो डाउनलोड करके भेज दो", "Video download karke bhej do"),
            ("१५ अगस्त", "15 august"),
            ("स्वागत है, इसमें फूल और फर्क", "Swagat hai, ismein phool aur fark"),
            ("सारी चीज़ें", "Saari cheezein"),
            ("OK ठीक है", "OK theek hai"),
        ] {
            assert_eq!(write(hi), latin);
        }
        // both ways to write a nukta letter
        assert_eq!(write("ज\u{93C}रूर"), "Zaroor");
        assert_eq!(write("\u{95B}रूर"), "Zaroor");
        assert_eq!(write(""), "");
    }

    #[test]
    fn nothing_is_left_in_devanagari() {
        for w in ["क्षत्रिय", "ज्ञान", "दुःख", "ऋषि", "ॐ", "संबंध", "स्त्री", "्क", "ं", "प्रश्न", "श्रृंखला"] {
            assert!(!write(w).chars().any(devanagari), "{w}: {}", write(w));
        }
    }
}
