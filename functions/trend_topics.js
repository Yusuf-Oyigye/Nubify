"use strict";

// ===================================================
// NUB TREND: TOPIC DETECTION
//
// Finds the topics in a piece of text:
// - hashtags (#AnatomyExam), and
// - phrases of 2-3 meaningful words in a row
//   (Anatomy Exam, NUB Football Final).
// Every topic gets a key that ignores case, spaces,
// punctuation, accents, hashtag vs no hashtag and a simple
// plural "s", so #AnatomyExam, "Anatomy Exam" and
// "anatomy exams" all become the same topic: anatomyexam.
// Single plain words never trend on their own (only as a
// hashtag), so everyday words cannot fill the list.
// ===================================================

const MAX_TOPICS = 6;
const MAX_KEY = 40;

// Words that do not make a topic (English, Pidgin, a few
// Arabic, time words and very common verbs).
const STOP = new Set(`
a an the and or but if then so as at by for from in into of off on onto out over to up with without about above
after again against all also am any are aren't be because been before being below between both can can't cannot
could couldn't did didn't do does doesn't doing don't down during each few further had hadn't has hasn't have
haven't having he he'd he'll he's her here here's hers herself him himself his how how's i i'd i'll i'm i've is
isn't it it's its itself let's me more most mustn't my myself no nor not now only other ought our ours ourselves
own same she she'd she'll she's should shouldn't some such than that that's their theirs them themselves there
there's these they they'd they'll they're they've this those through too under until very was wasn't we we'd
we'll we're we've were weren't what what's when when's where where's which while who who's whom why why's will
won't would wouldn't you you'd you'll you're you've your yours yourself yourselves just like get got go going
gone went come came coming make made take took see saw know knew think want need please really still even ever
much many one two three first last next new old good bad great big small lot lots thing things way
today tomorrow yesterday tonight time times now soon later always
never yes yeah yea ok okay lol lmao omg wow guys guy everyone someone anyone people person man men woman women
thanks thank hello hi hey bro sis dear abeg dey na wey una dem sef abi sha oo ooo wetin weti don wan fit make
oya biko jare joor walahi wallahi inshallah mashallah alhamdulillah amin ameen
في من على الى إلى عن مع ان أن إن هذا هذه ذلك التي الذي كان كانت ما لا لم لن قد يا و او أو ثم كل بعد قبل عند جدا جداً
`.split(/\s+/).filter((w) => w.length > 0));

function plain(text) {
  return String(text || "").normalize("NFKD").replace(/\p{M}/gu, "");
}

function stem(word) {
  const w = word.toLowerCase();
  if (w.length > 4 && w.endsWith("s") && !/(ss|us|is)$/.test(w)) return w.slice(0, -1);
  return w;
}

function keyOf(words) {
  return words.map((w) => stem(plain(w)).replace(/[^\p{L}\p{N}]/gu, "")).join("").slice(0, MAX_KEY);
}

function isContent(word) {
  const lower = plain(word).toLowerCase();
  if (STOP.has(lower)) return false;
  if (/^\p{N}+$/u.test(lower)) return false;
  // Two-letter words only count as acronyms (e.g. "AI").
  if (lower.length < 3) return /^\p{Lu}{2}$/u.test(word);
  return true;
}

// "AnatomyExam" -> ["Anatomy", "Exam"]; "anatomy_exam" -> ["anatomy", "exam"].
function hashtagWords(tag) {
  return tag
    .replace(/_/g, " ")
    .replace(/(\p{Ll})(\p{Lu})/gu, "$1 $2")
    .replace(/(\p{Lu})(\p{Lu}\p{Ll})/gu, "$1 $2")
    .replace(/(\p{L})(\p{N})/gu, "$1 $2")
    .split(/\s+/)
    .filter((w) => w.length > 0);
}

// Returns [{key, display, hashtag}] (at most MAX_TOPICS,
// hashtags first, no duplicate keys).
function extractTopics(text) {
  const source = String(text || "").slice(0, 5000);
  const found = new Map();
  const add = (key, display, hashtag) => {
    if (!key || key.length < 3 || found.has(key) || found.size >= MAX_TOPICS) return;
    found.set(key, {key, display: display.slice(0, 60), hashtag});
  };

  // 1. Hashtags.
  for (const match of source.matchAll(/(^|[^\p{L}\p{N}_&])#([\p{L}\p{N}_]{2,40})/gu)) {
    const tag = match[2];
    if (/^[\p{N}_]+$/u.test(tag)) continue;
    add(keyOf(hashtagWords(tag)), `#${tag}`, true);
  }

  // 2. Phrases: runs of meaningful words (links, @names
  // and hashtags removed). Runs of 2-3 words become one
  // topic; longer runs give their word pairs.
  const cleaned = source
    .replace(/https?:\/\/\S+/gi, " ")
    .replace(/[@#][\p{L}\p{N}_.]+/gu, " ");
  for (const sentence of cleaned.split(/[.!?,;:\n()"“”[\]{}|/\\]+/)) {
    const words = sentence.match(/[\p{L}\p{N}'’]+/gu) || [];
    let run = [];
    const flush = () => {
      if (run.length === 2 || run.length === 3) {
        add(keyOf(run), run.join(" "), false);
      } else if (run.length > 3) {
        for (let i = 0; i + 1 < run.length; i++) add(keyOf(run.slice(i, i + 2)), `${run[i]} ${run[i + 1]}`, false);
      }
      run = [];
    };
    for (const raw of words) {
      const word = raw.replace(/[’']s$/u, "").replace(/['’]/g, "");
      if (word && isContent(word)) run.push(word);
      else flush();
    }
    flush();
  }
  return [...found.values()];
}

// The best name to show for a topic: the most used
// spelling; on a tie, the one with a hashtag or more
// capital letters ("#AnatomyExam" over "anatomy exam").
function bestDisplay(variants) {
  let best = "";
  let bestScore = -1;
  for (const [display, count] of Object.entries(variants || {})) {
    const capitals = (display.match(/\p{Lu}/gu) || []).length;
    const score = Number(count) * 100 + (display.startsWith("#") ? 50 : 0) + Math.min(capitals, 20);
    if (score > bestScore) {
      best = display;
      bestScore = score;
    }
  }
  return best;
}

module.exports = {extractTopics, bestDisplay, keyOf, stem};
