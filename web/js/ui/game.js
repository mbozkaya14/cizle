// Geçici görünüm: Task 15/16'da gerçek ekranla değiştirilir.
export function mountGame(container) {
  const p = document.createElement('p');
  container.append(p);
  return { update(state) { p.textContent = 'game: ' + state.room.code; }, unmount() {} };
}
