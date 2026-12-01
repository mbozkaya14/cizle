// Geçici görünüm: Task 15/16'da gerçek ekranla değiştirilir.
export function mountResults(container) {
  const p = document.createElement('p');
  container.append(p);
  return { update(state) { p.textContent = 'results: ' + state.room.code; }, unmount() {} };
}
