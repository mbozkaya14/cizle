// Veritabanı fonksiyonlarının (RPC) ince sarmalayıcıları.
// Hata durumunda ApiError fırlatılır; `code` sunucunun hata kodudur (ör. ROOM_FULL).
import { getClient } from './supabase.js';
import { errorCode } from './errors.js';

export class ApiError extends Error {
  /** @param {string} code @param {unknown} [cause] */
  constructor(code, cause) {
    super(code);
    this.code = code;
    this.cause = cause;
  }
}

/** @param {string} name @param {Record<string, unknown>} [args] */
async function rpc(name, args = {}) {
  let res;
  try {
    res = await getClient().rpc(name, args);
  } catch (e) {
    throw new ApiError('SERVER_UNAVAILABLE', e);
  }
  if (res.error) throw new ApiError(errorCode(res.error, res.status), res.error);
  return res.data;
}

export const createRoom = (nickname, color) => rpc('create_room', { p_nickname: nickname, p_color: color });
export const joinRoom = (code, nickname, color, reclaim = false) =>
  rpc('join_room', { p_code: code, p_nickname: nickname, p_color: color, p_reclaim: reclaim });
export const leaveRoom = (roomId) => rpc('leave_room', { p_room_id: roomId });
export const heartbeat = (roomId) => rpc('heartbeat', { p_room_id: roomId });
export const serverNow = () => rpc('server_now');
export const updateSettings = (roomId, turnSeconds, targetScore, categories) =>
  rpc('update_settings', { p_room_id: roomId, p_turn_seconds: turnSeconds, p_target_score: targetScore, p_categories: categories });
export const transferOwner = (roomId, playerId) => rpc('transfer_owner', { p_room_id: roomId, p_player_id: playerId });
export const kickPlayer = (roomId, playerId) => rpc('kick_player', { p_room_id: roomId, p_player_id: playerId });
export const startGame = (roomId) => rpc('start_game', { p_room_id: roomId });
export const chooseWord = (turnId, index) => rpc('choose_word', { p_turn_id: turnId, p_index: index });
export const submitGuess = (turnId, guess) => rpc('submit_guess', { p_turn_id: turnId, p_guess: guess });
export const tick = (roomId) => rpc('tick', { p_room_id: roomId });
export const getRoomState = (roomId) => rpc('get_room_state', { p_room_id: roomId });
export const addRoomWord = (roomId, word) => rpc('add_room_word', { p_room_id: roomId, p_word: word });
export const removeRoomWord = (roomId, word) => rpc('remove_room_word', { p_room_id: roomId, p_word: word });
export const playAgain = (roomId) => rpc('play_again', { p_room_id: roomId });
