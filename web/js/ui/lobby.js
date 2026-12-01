// Geçici görünüm: Task 15/16'da gerçek ekranla değiştirilir.
export function mountLobby(container) {
  const p = document.createElement('p');
  container.append(p);
  return { update(state) { p.textContent = 'lobby: ' + state.room.code; }, unmount() {} };
}
