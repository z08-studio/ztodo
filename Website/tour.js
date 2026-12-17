const switcher = document.querySelector('.switcher');
const buttons = [...switcher.querySelectorAll('button')];

function showView(id) {
  for (const button of buttons) {
    const target = button.getAttribute('aria-controls');
    const selected = target === id;
    button.setAttribute('aria-pressed', String(selected));
    document.getElementById(target).hidden = !selected;
    document.querySelector('[data-for="' + target + '"]').hidden = !selected;
  }
}

for (const button of buttons) {
  button.addEventListener('click', () => showView(button.getAttribute('aria-controls')));
}
switcher.hidden = false;
