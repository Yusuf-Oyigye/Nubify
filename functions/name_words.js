"use strict";

//===================================================
// NAME WORDS (users/{uid}.searchWords)
//
// The words of a person's full name and username, in
// lower case: "Yusuf Muhammad Oyigye" + "digitaldoc" ->
// ["yusuf", "muhammad", "oyigye", "digitaldoc"].
// NUB Trend uses them for its People tab: a topic like
// "Oyigye" or "#YusufOyigye" finds the people whose name
// has those words. Only the server writes this field.
// Existing accounts get it from the daily username job
// (nubifyUsernameBackfill); changes after that come from
// nubifyUserWords below.
//===================================================

const {onDocumentWritten} = require("firebase-functions/v2/firestore");
const {getFirestore} = require("firebase-admin/firestore");

const MAX_WORDS = 12;

function wordsOf(text) {
  return String(text || "")
    .normalize("NFKD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .split(/[^\p{L}\p{N}]+/u)
    .filter((w) => w.length >= 2);
}

function nameWords(data) {
  const d = data || {};
  const fullName = d.fullName || d.name || d.displayName || "";
  const username = String(d.username || "").trim().toLowerCase();
  const words = new Set(wordsOf(fullName));
  if (username.length >= 2) {
    words.add(username);
    for (const part of wordsOf(username)) words.add(part);
  }
  return [...words].slice(0, MAX_WORDS);
}

function sameWords(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false;
  return a.every((w, i) => w === b[i]);
}

exports.nubifyUserWords = onDocumentWritten(
  {document: "users/{uid}", region: "europe-west1"},
  async (event) => {
    const after = event.data && event.data.after;
    if (!after || !after.exists) return;
    const data = after.data();
    const words = nameWords(data);
    // Nothing to do (this also stops the update below from
    // running the trigger again and again).
    if (sameWords(words, data.searchWords)) return;
    await getFirestore().doc(`users/${event.params.uid}`).update({searchWords: words});
  },
);

exports.nameWords = nameWords;
exports.sameWords = sameWords;
