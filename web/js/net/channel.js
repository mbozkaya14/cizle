// Odanın Realtime kanalı: oyun olayları (veritabanından), çizim ve tepkiler
// (istemciden istemciye) ve kimin bağlı olduğu (Presence).

export const CHANNEL_EVENTS = [
  'state_changed', 'guess_pattern', 'player_solved',
  'stroke', 'undo', 'clear', 'canvas_sync_request', 'canvas_sync', 'reaction',
];

/**
 * @param {any} client SupabaseClient
 * @param {string} roomId
 * @param {string} playerId
 * @param {{
 *   onEvent: (event: string, payload: any) => void,
 *   onPresence?: (playerIds: string[]) => void,
 *   onStatus?: (status: string) => void,
 * }} handlers
 */
export async function joinRoomChannel(client, roomId, playerId, { onEvent, onPresence, onStatus }) {
  const { data } = await client.auth.getSession();
  if (data.session) await client.realtime.setAuth(data.session.access_token);
  const ch = client.channel(`room:${roomId}`, {
    config: { private: true, broadcast: { self: false }, presence: { key: playerId } },
  });
  for (const ev of CHANNEL_EVENTS) {
    ch.on('broadcast', { event: ev }, (msg) => onEvent(ev, msg.payload ?? {}));
  }
  ch.on('presence', { event: 'sync' }, () => onPresence?.(Object.keys(ch.presenceState())));
  ch.subscribe((status) => {
    onStatus?.(status);
    if (status === 'SUBSCRIBED') ch.track({ player_id: playerId });
  });
  return {
    /** @param {string} event @param {any} payload */
    send(event, payload) {
      return ch.send({ type: 'broadcast', event, payload });
    },
    leave() {
      return client.removeChannel(ch);
    },
  };
}
