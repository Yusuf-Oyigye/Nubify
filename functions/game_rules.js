"use strict";
//===================================================
// GAME RULES THE SERVER NEEDS (no Firebase in here, so
// they can be tested with plain node)
//
// When a player has been away for 5 minutes and no phone
// is open to notice, the server takes them out of the game
// (they lose). These mirror the app's Dart rules:
//   Pool       PoolGameState.withoutPlayer / scoreOf
//   Turn games TurnState.markOut + each game's remove/scores
//===================================================

const TURN_GAMES = [
  "xo", "ludo", "whot", "chess", "draughts", "dominoes", "ayo", "dots",
  "senet", "dara", "carrom",
];

/** Seconds for one move (same as the app). */
const TURN_SECONDS = {
  pool: 60,
  xo: 30,
  ludo: 30,
  whot: 45,
  draughts: 60,
  chess: 90,
  dominoes: 30,
  ayo: 30,
  dots: 30,
  senet: 30,
  dara: 30,
  carrom: 45,
};

const LUDO_HOME = 56;

function list(value) {
  return Array.isArray(value) ? value.map(String) : [];
}

function clone(value) {
  return JSON.parse(JSON.stringify(value || {}));
}

/** The next player still in the game after [from]. */
function nextActive(order, out, from) {
  const start = order.indexOf(from);
  for (let step = 1; step <= order.length; step++) {
    const candidate = order[(start + step + order.length) % order.length];
    if (!out.includes(candidate)) return candidate;
  }
  return from;
}

//===================================================
// POOL
//===================================================

function removeFromPool(state, uid) {
  const s = clone(state);
  const order = list(s.order);
  const out = list(s.out);
  if (!out.includes(uid)) out.push(uid);
  s.out = out;
  const left = order.filter((p) => !out.includes(p));
  s.event = "playerLeft";
  s.eventBy = uid;
  if (left.length <= 1) {
    s.finished = true;
    s.winnerId = left.length ? left[0] : null;
    return s;
  }
  if (s.turn === uid) {
    s.turn = nextActive(order, out, uid);
    s.ballInHand = true;
  }
  return s;
}

function poolScores(state) {
  const order = list(state.order);
  const balls = Array.isArray(state.balls) ? state.balls : [];
  const groups = state.groups || {};
  const scores = state.scores || {};
  const eightBall = (state.mode || "eightBall") === "eightBall";
  const result = {};
  for (const uid of order) {
    if (!eightBall) {
      result[uid] = Number(scores[uid] || 0);
      continue;
    }
    const group = groups[uid];
    let potted = 0;
    if (group) {
      const left = balls.filter((b) => {
        const n = Number(b.n);
        const inGroup = group === "solids" ? n >= 1 && n <= 7 : n >= 9 && n <= 15;
        return inGroup && b.p !== true;
      }).length;
      potted = 7 - left;
    }
    result[uid] = potted + (state.finished && state.winnerId === uid ? 1 : 0);
  }
  return result;
}

//===================================================
// TURN GAMES
//===================================================

function removeFromTurnGame(game, state, uid) {
  const s = clone(state);
  const order = list(s.order);
  const out = list(s.out);
  const wasTurn = s.turn === uid;

  if (game === "whot") {
    // Their cards go to the bottom of the market.
    const hands = s.hands || {};
    s.deck = [...list(hands[uid]), ...list(s.deck)];
    hands[uid] = [];
    s.hands = hands;
    if (wasTurn) {
      s.pending = 0;
      s.pendingNum = 0;
    }
  }

  if (game === "dominoes") {
    // Their tiles go to the bottom of the boneyard.
    const hands = s.hands || {};
    s.boneyard = [...list(hands[uid]), ...list(s.boneyard)];
    hands[uid] = [];
    s.hands = hands;
    s.passes = 0;
  }

  if (!out.includes(uid)) out.push(uid);
  s.out = out;
  const left = order.filter((p) => !out.includes(p));
  if (left.length <= 1) {
    s.over = true;
    s.winner = left.length ? left[0] : "";
    s.result = "left";
  } else if (wasTurn) {
    s.turn = nextActive(order, out, uid);
  }
  if (game === "senet") s.phase = "roll";
  if (game === "dara" && s.take === uid) s.take = "";
  if (game === "ludo" && wasTurn) {
    s.phase = "roll";
    s.sixes = 0;
  }
  s.last = {by: uid, kind: "left"};
  s.moveNo = Number(s.moveNo || 0) + 1;
  return s;
}

function turnScores(game, state) {
  const order = list(state.order);
  const winner = String(state.winner || "");
  const result = {};
  for (const uid of order) {
    switch (game) {
      case "xo":
        result[uid] = winner ?
          (uid === winner ? 3 : 0) :
          (state.over && state.result === "draw" ? 1 : 0);
        break;
      case "chess":
        result[uid] = winner ? (uid === winner ? 3 : 0) : 1;
        break;
      case "draughts":
        result[uid] = Number((state.taken || {})[uid] || 0) + (winner ? 0 : 1);
        break;
      case "ludo":
        result[uid] = list((state.tokens || {})[uid])
            .filter((p) => Number(p) === LUDO_HOME).length;
        break;
      case "whot": {
        let left = 0;
        for (const other of order) {
          if (other !== winner) left += list((state.hands || {})[other]).length;
        }
        result[uid] = uid === winner ? left : 0;
        break;
      }
      case "dominoes": {
        // The winner scores the dots left in the other hands.
        let dots = 0;
        for (const other of order) {
          if (other === winner) continue;
          for (const tile of list((state.hands || {})[other])) {
            dots += Number(tile[0] || 0) + Number(tile[1] || 0);
          }
        }
        result[uid] = winner && uid === winner ? dots : 0;
        break;
      }
      case "ayo":
        result[uid] = Number((state.store || {})[uid] || 0);
        break;
      case "senet":
        result[uid] = list((state.pieces || {})[uid])
            .filter((p) => Number(p) === 31).length;
        break;
      case "dara": {
        const mark = order.indexOf(uid) === 1 ? "b" : "a";
        result[uid] = String(state.board || "").split("")
            .filter((c) => c === mark).length +
          Number((state.toPlace || {})[uid] || 0);
        break;
      }
      case "carrom": {
        const color = String((state.colors || {})[uid] || "w");
        const coins = Array.isArray(state.coins) ? state.coins : [];
        let pocketed = 0;
        for (let i = color === "w" ? 1 : 10, k = 0; k < 9; i++, k++) {
          if (Number(coins[i * 2]) < 0) pocketed++;
        }
        result[uid] = pocketed + (state.queen === uid ? 3 : 0);
        break;
      }
      case "dots": {
        const seat = String(order.indexOf(uid));
        result[uid] = String(state.boxes || "").split("")
            .filter((box) => box === seat).length;
        break;
      }
      default:
        result[uid] = 0;
    }
  }
  return result;
}

/**
 * Take [uid] out of a game. Returns {state, finished, winner,
 * scores} or null for a game this server does not know.
 */
function removePlayer(game, state, uid) {
  if (game === "pool") {
    const next = removeFromPool(state, uid);
    return {
      state: next,
      finished: next.finished === true,
      winner: next.winnerId || null,
      scores: poolScores(next),
    };
  }
  if (TURN_GAMES.includes(game)) {
    const next = removeFromTurnGame(game, state, uid);
    return {
      state: next,
      finished: next.over === true,
      winner: next.winner || null,
      scores: turnScores(game, next),
    };
  }
  return null;
}

module.exports = {
  TURN_SECONDS,
  removePlayer,
  removeFromPool,
  removeFromTurnGame,
  poolScores,
  turnScores,
};
