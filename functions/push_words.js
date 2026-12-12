"use strict";

//===================================================
// NUBIFY PHONE NOTIFICATION WORDS
//
// What the pop-ups say, in the six app languages.
// Used by push.js; tested by test/push_words.test.js.
//===================================================

const LANGUAGES = ["en", "ar", "fr", "ha", "yo", "hi"];

//===================================================
// WORDS
//
// {name} = who did it, {text} = what they wrote.
// A pair is [he, she]: Arabic and Hausa verbs change
// with the person's gender.
//===================================================

const ACTIONS = {
  replyReply: {
    en: "{name} replied to your reply",
    ar: ["{name} ردّ على ردّك", "{name} ردّت على ردّك"],
    fr: "{name} a répondu à votre réponse",
    ha: ["{name} ya amsa amsarku", "{name} ta amsa amsarku"],
    yo: "{name} fèsì sí èsì rẹ",
    hi: "{name} ने आपके जवाब का जवाब दिया",
  },
  mention: {
    en: "{name} mentioned you in a comment",
    ar: ["{name} أشار إليك في تعليق", "{name} أشارت إليك في تعليق"],
    fr: "{name} vous a mentionné(e) dans un commentaire",
    ha: ["{name} ya ambace ku a wani sharhi", "{name} ta ambace ku a wani sharhi"],
    yo: "{name} dárúkọ rẹ nínú ọ̀rọ̀ kan",
    hi: "{name} ने एक टिप्पणी में आपका ज़िक्र किया",
  },
  commentLike: {
    en: "{name} liked your comment",
    ar: ["{name} أُعجب بتعليقك", "{name} أُعجبت بتعليقك"],
    fr: "{name} a aimé votre commentaire",
    ha: ["{name} ya so sharhinku", "{name} ta so sharhinku"],
    yo: "{name} fẹ́ràn ọ̀rọ̀ rẹ",
    hi: "{name} ने आपकी टिप्पणी पसंद की",
  },
  replyLike: {
    en: "{name} liked your reply",
    ar: ["{name} أُعجب بردّك", "{name} أُعجبت بردّك"],
    fr: "{name} a aimé votre réponse",
    ha: ["{name} ya so amsarku", "{name} ta so amsarku"],
    yo: "{name} fẹ́ràn èsì rẹ",
    hi: "{name} ने आपका जवाब पसंद किया",
  },
  groupAdded: {
    en: "{name} added you to a group",
    ar: ["{name} أضافك إلى مجموعة", "{name} أضافتك إلى مجموعة"],
    fr: "{name} vous a ajouté(e) à un groupe",
    ha: ["{name} ya saka ku a wata ƙungiya", "{name} ta saka ku a wata ƙungiya"],
    yo: "{name} fi ọ́ kún ẹgbẹ́ kan",
    hi: "{name} ने आपको एक ग्रुप में जोड़ा",
  },
  groupJoinAccepted: {
    en: "{name} accepted your request to join the group",
    ar: ["{name} قبل طلب انضمامك إلى المجموعة", "{name} قبلت طلب انضمامك إلى المجموعة"],
    fr: "{name} a accepté votre demande pour rejoindre le groupe",
    ha: [
      "{name} ya amince da buƙatarku ta shiga ƙungiyar",
      "{name} ta amince da buƙatarku ta shiga ƙungiyar",
    ],
    yo: "{name} gba ìbéèrè rẹ láti darapọ̀ mọ́ ẹgbẹ́ náà",
    hi: "{name} ने ग्रुप में शामिल होने का आपका अनुरोध स्वीकार किया",
  },
  gameTurn: {
    en: "{name} played. It's your turn!",
    ar: ["{name} لعب. إنه دورك!", "{name} لعبت. إنه دورك!"],
    fr: "{name} a joué. C'est votre tour !",
    ha: ["{name} ya buga. Lokacinka ne!", "{name} ta buga. Lokacinka ne!"],
    yo: "{name} ti ṣeré. Ìgbà rẹ ni!",
    hi: "{name} ने चाल चली। अब आपकी बारी!",
  },
  like: {
    en: "{name} liked your post",
    ar: ["{name} أُعجب بمنشورك", "{name} أُعجبت بمنشورك"],
    fr: "{name} a aimé votre publication",
    ha: ["{name} ya so rubutunku", "{name} ta so rubutunku"],
    yo: "{name} fẹ́ràn ìfìwéránṣẹ́ rẹ",
    hi: "{name} ने आपकी पोस्ट पसंद की",
  },
  comment: {
    en: "{name} commented on your post",
    ar: ["{name} علّق على منشورك", "{name} علّقت على منشورك"],
    fr: "{name} a commenté votre publication",
    ha: [
      "{name} ya yi sharhi a kan rubutunku",
      "{name} ta yi sharhi a kan rubutunku",
    ],
    yo: "{name} sọ̀rọ̀ lórí ìfìwéránṣẹ́ rẹ",
    hi: "{name} ने आपकी पोस्ट पर टिप्पणी की",
  },
  reply: {
    en: "{name} replied to your comment",
    ar: ["{name} ردّ على تعليقك", "{name} ردّت على تعليقك"],
    fr: "{name} a répondu à votre commentaire",
    ha: ["{name} ya amsa sharhinku", "{name} ta amsa sharhinku"],
    yo: "{name} fèsì sí ọ̀rọ̀ rẹ",
    hi: "{name} ने आपकी टिप्पणी का जवाब दिया",
  },
  repost: {
    en: "{name} reposted your post",
    ar: ["{name} أعاد نشر منشورك", "{name} أعادت نشر منشورك"],
    fr: "{name} a republié votre publication",
    ha: [
      "{name} ya sake wallafa rubutunku",
      "{name} ta sake wallafa rubutunku",
    ],
    yo: "{name} tún ìfìwéránṣẹ́ rẹ fi ránṣẹ́",
    hi: "{name} ने आपकी पोस्ट रीपोस्ट की",
  },
  quoteRepost: {
    en: "{name} quoted your post",
    ar: ["{name} اقتبس منشورك", "{name} اقتبست منشورك"],
    fr: "{name} a cité votre publication",
    ha: [
      "{name} ya sake wallafa rubutunku da tsokaci",
      "{name} ta sake wallafa rubutunku da tsokaci",
    ],
    yo: "{name} fi ọ̀rọ̀ tún ìfìwéránṣẹ́ rẹ fi ránṣẹ́",
    hi: "{name} ने आपकी पोस्ट को कोट किया",
  },
  tag: {
    en: "{name} tagged you in a post",
    ar: ["{name} أشار إليك في منشور", "{name} أشارت إليك في منشور"],
    fr: "{name} vous a identifié(e) dans une publication",
    ha: [
      "{name} ya ambace ku a wani rubutu",
      "{name} ta ambace ku a wani rubutu",
    ],
    yo: "{name} dárúkọ rẹ nínú ìfìwéránṣẹ́ kan",
    hi: "{name} ने आपको एक पोस्ट में टैग किया",
  },
  follow: {
    en: "{name} started following you",
    ar: ["{name} بدأ متابعتك", "{name} بدأت متابعتك"],
    fr: "{name} a commencé à vous suivre",
    ha: ["{name} ya fara bin ku", "{name} ta fara bin ku"],
    yo: "{name} bẹ̀rẹ̀ sí í tẹ̀lé ọ",
    hi: "{name} ने आपको फ़ॉलो करना शुरू किया",
  },
  storyTag: {
    en: "{name} tagged you in a story",
    ar: ["{name} أشار إليك في قصة", "{name} أشارت إليك في قصة"],
    fr: "{name} vous a identifié(e) dans une story",
    ha: [
      "{name} ya ambace ku a wani labari",
      "{name} ta ambace ku a wani labari",
    ],
    yo: "{name} dárúkọ rẹ nínú ìtàn kan",
    hi: "{name} ने आपको एक स्टोरी में टैग किया",
  },
  storyLike: {
    en: "{name} liked your story",
    ar: ["{name} أُعجب بقصتك", "{name} أُعجبت بقصتك"],
    fr: "{name} a aimé votre story",
    ha: ["{name} ya so labarinku", "{name} ta so labarinku"],
    yo: "{name} fẹ́ràn ìtàn rẹ",
    hi: "{name} ने आपकी स्टोरी पसंद की",
  },
  storyAdded: {
    en: "{name} added a new story",
    ar: ["{name} أضاف قصة جديدة", "{name} أضافت قصة جديدة"],
    fr: "{name} a ajouté une nouvelle story",
    ha: ["{name} ya ƙara sabon labari", "{name} ta ƙara sabon labari"],
    yo: "{name} fi ìtàn tuntun kún un",
    hi: "{name} ने नई स्टोरी जोड़ी",
  },
  storyReply: {
    en: "{name} replied to your story",
    ar: ["{name} ردّ على قصتك", "{name} ردّت على قصتك"],
    fr: "{name} a répondu à votre story",
    ha: ["{name} ya amsa labarinku", "{name} ta amsa labarinku"],
    yo: "{name} fèsì sí ìtàn rẹ",
    hi: "{name} ने आपकी स्टोरी का जवाब दिया",
  },
  storyReshare: {
    en: "{name} shared your story",
    ar: ["{name} شارك قصتك", "{name} شاركت قصتك"],
    fr: "{name} a partagé votre story",
    ha: ["{name} ya raba labarinku", "{name} ta raba labarinku"],
    yo: "{name} pín ìtàn rẹ",
    hi: "{name} ने आपकी स्टोरी शेयर की",
  },
  gameInvite: {
    en: "{name} invited you to play a game",
    ar: ["{name} دعاك إلى لعبة", "{name} دعتك إلى لعبة"],
    fr: "{name} vous invite à jouer",
    ha: [
      "{name} ya gayyace ka wasa",
      "{name} ta gayyace ka wasa",
    ],
    yo: "{name} pè ọ́ sí eré kan",
    hi: "{name} ने आपको खेलने के लिए बुलाया",
  },
};

// Chat messages that are not plain text.
const MESSAGES = {
  image: {
    en: "📷 Photo",
    ar: "📷 صورة",
    fr: "📷 Photo",
    ha: "📷 Hoto",
    yo: "📷 Àwòrán",
    hi: "📷 फ़ोटो",
  },
  video: {
    en: "🎥 Video",
    ar: "🎥 فيديو",
    fr: "🎥 Vidéo",
    ha: "🎥 Bidiyo",
    yo: "🎥 Fídíò",
    hi: "🎥 वीडियो",
  },
  voice: {
    en: "🎤 Voice message",
    ar: "🎤 رسالة صوتية",
    fr: "🎤 Message vocal",
    ha: "🎤 Saƙon murya",
    yo: "🎤 Ìfiránṣẹ́ ohùn",
    hi: "🎤 वॉइस मैसेज",
  },
  document: {
    en: "📄 Document",
    ar: "📄 مستند",
    fr: "📄 Document",
    ha: "📄 Takarda",
    yo: "📄 Ìwé",
    hi: "📄 दस्तावेज़",
  },
  sticker: {
    en: "Sticker",
    ar: "ملصق",
    fr: "Autocollant",
    ha: "Sitika",
    yo: "Sítíkà",
    hi: "स्टिकर",
  },
  post: {
    en: "Shared a post",
    ar: ["شارك منشورًا", "شاركت منشورًا"],
    fr: "A partagé une publication",
    ha: ["Ya raba wani rubutu", "Ta raba wani rubutu"],
    yo: "Pín ìfìwéránṣẹ́ kan",
    hi: "एक पोस्ट शेयर की",
  },
  storyShare: {
    en: "Shared a story",
    ar: ["شارك قصة", "شاركت قصة"],
    fr: "A partagé une story",
    ha: ["Ya raba wani labari", "Ta raba wani labari"],
    yo: "Pín ìtàn kan",
    hi: "एक स्टोरी शेयर की",
  },
  product: {
    en: "Shared a product",
    ar: ["شارك منتجًا", "شاركت منتجًا"],
    fr: "A partagé un produit",
    ha: ["Ya raba wani kaya", "Ta raba wani kaya"],
    yo: "Pín ọjà kan",
    hi: "एक प्रोडक्ट शेयर किया",
  },
  storyReply: {
    en: "Replied to your story: {text}",
    ar: ["ردّ على قصتك: {text}", "ردّت على قصتك: {text}"],
    fr: "A répondu à votre story : {text}",
    ha: ["Ya amsa labarinku: {text}", "Ta amsa labarinku: {text}"],
    yo: "Fèsì sí ìtàn rẹ: {text}",
    hi: "आपकी स्टोरी का जवाब: {text}",
  },
  other: {
    en: "New message",
    ar: "رسالة جديدة",
    fr: "Nouveau message",
    ha: "Sabon saƙo",
    yo: "Ìfiránṣẹ́ tuntun",
    hi: "नया संदेश",
  },
};

//===================================================
// FROM NUBIFY ITSELF
//
// Badges, staff roles, pins, reports and reminders.
// {text} = the number of words or the role.
//===================================================

const SYSTEM = {
  badgeBlue: {
    en: "Nubify gave you the Blue verification badge.",
    ar: "منحك Nubify شارة التوثيق الزرقاء.",
    fr: "Nubify vous a donné le badge de vérification bleu.",
    ha: "Nubify ya ba ku alamar tabbatarwa mai shuɗi.",
    yo: "Nubify fún ọ ní àmì ìjẹ́rìísí búlúù.",
    hi: "Nubify ने आपको नीला वेरिफ़िकेशन बैज दिया।",
  },
  badgeGreen: {
    en: "Nubify gave you the Green verification badge.",
    ar: "منحك Nubify شارة التوثيق الخضراء.",
    fr: "Nubify vous a donné le badge de vérification vert.",
    ha: "Nubify ya ba ku alamar tabbatarwa mai kore.",
    yo: "Nubify fún ọ ní àmì ìjẹ́rìísí ewé.",
    hi: "Nubify ने आपको हरा वेरिफ़िकेशन बैज दिया।",
  },
  adminRole: {
    en: "You are now on the Nubify team as {text}.",
    ar: "أنت الآن في فريق Nubify بصفة {text}.",
    fr: "Vous faites maintenant partie de l'équipe Nubify : {text}.",
    ha: "Yanzu kana cikin tawagar Nubify a matsayin {text}.",
    yo: "O ti wà nínú ẹgbẹ́ Nubify báyìí gẹ́gẹ́ bí {text}.",
    hi: "अब आप Nubify टीम में {text} के रूप में हैं।",
  },
  postPinned: {
    en: "Nubify pinned your post for everyone to see.",
    ar: "ثبّت Nubify منشورك ليراه الجميع.",
    fr: "Nubify a épinglé votre publication pour que tout le monde la voie.",
    ha: "Nubify ya maƙala rubutunka don kowa ya gani.",
    yo: "Nubify ti so ìfiránṣẹ́ rẹ mọ́ òkè kí gbogbo ènìyàn lè rí i.",
    hi: "Nubify ने आपकी पोस्ट सबके लिए पिन की।",
  },
  reportActioned: {
    en: "Thank you for your report. A Nubify moderator reviewed it and took action.",
    ar: "شكرًا على بلاغك. راجعه مشرف من Nubify واتخذ إجراءً.",
    fr: "Merci pour votre signalement. Un modérateur Nubify l'a examiné et a agi.",
    ha: "Na gode da rahotonka. Wani mai kula na Nubify ya duba shi kuma ya ɗauki mataki.",
    yo: "O ṣé fún ìjábọ̀ rẹ. Alábòójútó Nubify kan ti wò ó, ó sì ti gbé ìgbésẹ̀.",
    hi: "आपकी रिपोर्ट के लिए धन्यवाद। Nubify के एक मॉडरेटर ने इसे देखा और कार्रवाई की।",
  },
  reportDismissed: {
    en: "Thank you for your report. A Nubify moderator reviewed it and found it does not break the community rules.",
    ar: "شكرًا على بلاغك. راجعه مشرف من Nubify ووجد أنه لا يخالف قواعد المجتمع.",
    fr: "Merci pour votre signalement. Un modérateur Nubify l'a examiné et a estimé qu'il ne viole pas les règles de la communauté.",
    ha: "Na gode da rahotonka. Wani mai kula na Nubify ya duba shi kuma ya ga bai saɓa wa dokokin al’umma ba.",
    yo: "O ṣé fún ìjábọ̀ rẹ. Alábòójútó Nubify kan ti wò ó, ó sì rí i pé kò rú òfin àwùjọ.",
    hi: "आपकी रिपोर्ट के लिए धन्यवाद। Nubify के एक मॉडरेटर ने इसे देखा और पाया कि यह सामुदायिक नियम नहीं तोड़ता।",
  },
  arabicReminder: {
    en: "{text} Egyptian Arabic words are ready for today.",
    ar: "{text} كلمة من العامية المصرية جاهزة لليوم.",
    fr: "{text} mots d'arabe égyptien sont prêts pour aujourd'hui.",
    ha: "Kalmomin Larabcin Masar {text} sun shirya don yau.",
    yo: "Ọ̀rọ̀ Lárúbáwá Íjíbítì {text} ti ṣetán fún òní.",
    hi: "आज के लिए मिस्री अरबी के {text} शब्द तैयार हैं।",
  },
};

/** [message] with its {words} filled in from [params]. */
function fill(message, params = {}) {
  return String(message || "").replace(/\{(\w+)\}/g, (match, key) =>
    params[key] !== undefined && params[key] !== null ? String(params[key]) : match);
}

/** The words for [language], filled in. */
function words(entry, language, {name = "", text = "", female = false} = {}) {
  let line = entry[language] || entry.en;
  if (Array.isArray(line)) line = line[female ? 1 : 0];
  return line.replace("{name}", () => name).replace("{text}", () => text);
}

/** Text short enough for a notification. */
function clip(value, max = 160) {
  const text = String(value || "").replace(/\s+/g, " ").trim();
  return text.length > max ? `${text.slice(0, max - 1)}…` : text;
}

//===================================================
// CHAT MESSAGE TEXT
//===================================================

function messageText(message, language, sender) {
  const type = String(message.type || message.messageType || "text");
  const text = clip(message.text);

  if (type === "text") {
    return text || words(MESSAGES.other, language);
  }
  if (type === "document" && message.fileName) {
    return `📄 ${clip(message.fileName, 80)}`;
  }

  return words(MESSAGES[type] || MESSAGES.other, language, {
    text,
    female: sender.female,
  });
}

module.exports = {LANGUAGES, ACTIONS, SYSTEM, MESSAGES, words, clip, fill, messageText};
