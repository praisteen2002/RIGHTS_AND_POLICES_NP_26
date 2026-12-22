/*! Corporate picker of the employee View page: shows a <select> as a searchable list (name + code). The <select> stays the value:
 *  it is hidden, set when a corporate is picked, and its "change" event fires. Without JS the plain <select> is used.
 *  const pick = CorpPick(select); pick.sync() redraws it after the select's value was set by script. Strict CSP: no inline style.
 */
(() => {
    'use strict';
    const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
    const svg = (cls, paths) => {
        const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
        s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true'); s.setAttribute('class', cls);
        paths.forEach(d => { const p = document.createElementNS('http://www.w3.org/2000/svg', 'path'); p.setAttribute('d', d); s.append(p); });
        return s;
    };
    const initials = name => name.split(/\s+/).filter(Boolean).slice(0, 2).map(w => w[0]).join('').toUpperCase();

    window.CorpPick = function (select) {
        const items = Array.from(select.options).filter(o => o.value).map(o => ({ id: o.value, name: o.textContent.trim() }));
        const id = select.id + 'Pick';
        const root = el('div', 'cs cp'), field = el('div', 'cs-field'), input = el('input', 'cs-input');
        Object.assign(input, { type: 'text', id, autocomplete: 'off', spellcheck: false });
        const attrs = { role: 'combobox', 'aria-autocomplete': 'list', 'aria-expanded': 'false', 'aria-controls': id + 'List' };
        Object.keys(attrs).forEach(k => input.setAttribute(k, attrs[k]));
        const clear = el('button', 'cs-clear'); clear.type = 'button'; clear.setAttribute('aria-label', 'Clear corporate'); clear.title = 'Clear corporate';
        clear.append(svg('cs-ico', ['M6 6l12 12', 'M18 6 6 18']));
        const list = el('ul', 'cs-list'); list.id = id + 'List'; list.setAttribute('role', 'listbox'); list.setAttribute('aria-label', 'Corporates'); list.hidden = true;
        field.append(svg('cs-ico', ['M4 21V5a2 2 0 0 1 2-2h7a2 2 0 0 1 2 2v16', 'M15 9h3a2 2 0 0 1 2 2v10', 'M2 21h20', 'M8 7h3', 'M8 11h3', 'M8 15h3']), input, clear, svg('cs-ico cp-chev', ['m6 9 6 6 6-6']));
        root.append(field, list);
        select.hidden = true; select.required = false; select.after(root);
        const label = document.querySelector('label[for="' + select.id + '"]'); if (label) label.htmlFor = id;

        let open = false, shown = [], active = -1;
        const chosen = () => items.find(x => x.id === select.value);

        function sync() {
            const c = chosen();
            input.value = c ? c.name : ''; input.placeholder = 'Select a corporate';
            clear.hidden = !c; root.classList.toggle('has-value', !!c);
        }
        function mark(i) {
            active = i;
            Array.from(list.children).forEach((li, n) => li.classList.toggle('is-active', n === i));
            const li = i >= 0 ? list.children[i] : null;
            if (li) { input.setAttribute('aria-activedescendant', li.id); li.scrollIntoView({ block: 'nearest' }); } else input.removeAttribute('aria-activedescendant');
        }
        function draw(term) {
            const t = term.trim().toLowerCase();
            shown = items.filter(x => !t || x.name.toLowerCase().includes(t) || x.id.toLowerCase().includes(t));
            list.replaceChildren(...shown.map((x, i) => {
                const li = el('li', 'cs-opt'), text = el('span', 'cp-text'), on = x.id === select.value, av = el('span', 'app-avatar', initials(x.name));
                li.id = id + 'Opt' + i; li.setAttribute('role', 'option'); li.setAttribute('aria-selected', on ? 'true' : 'false');
                av.setAttribute('aria-hidden', 'true');
                text.append(el('span', 'cs-name', x.name), el('span', 'cs-sub', x.id)); li.append(av, text);
                if (on) li.append(svg('cs-ico cp-tick', ['M5 12.5 10 17 19 7']));
                li.addEventListener('mousedown', e => { e.preventDefault(); choose(x.id); });
                return li;
            }));
            if (!shown.length) { const li = el('li', 'cs-msg', items.length ? 'No corporate matches “' + term.trim() + '”.' : 'No corporates are available for your login.'); list.append(li); }
            const at = shown.findIndex(x => x.id === select.value);
            mark(shown.length ? (at >= 0 ? at : 0) : -1);
        }
        function show() {
            if (open) return;
            open = true; root.classList.add('is-open'); list.hidden = false; input.setAttribute('aria-expanded', 'true');
            const c = chosen(); input.value = ''; input.placeholder = c ? c.name : 'Type to search…';
            draw('');
        }
        function hide() {
            if (!open) return;
            open = false; root.classList.remove('is-open'); list.hidden = true; input.setAttribute('aria-expanded', 'false'); input.removeAttribute('aria-activedescendant');
            sync();
        }
        function choose(value) {
            const changed = select.value !== value;
            select.value = value; hide(); sync();
            if (changed) select.dispatchEvent(new Event('change', { bubbles: true }));
        }

        input.addEventListener('click', show);
        input.addEventListener('input', () => { const v = input.value; if (!open) { show(); input.value = v; } draw(v); });
        input.addEventListener('blur', hide);
        input.addEventListener('keydown', e => {
            if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
                e.preventDefault();
                if (!open) { show(); return; }
                if (shown.length) mark((active + (e.key === 'ArrowDown' ? 1 : -1) + shown.length) % shown.length);
            } else if (e.key === 'Enter') {
                e.preventDefault();
                if (!open) show(); else if (active >= 0) choose(shown[active].id);
            } else if (e.key === 'Escape' && open) { e.preventDefault(); hide(); }
        });
        clear.addEventListener('mousedown', e => e.preventDefault());
        clear.addEventListener('click', () => { choose(''); input.focus(); });
        sync();
        return { sync, focus: () => input.focus() };
    };
})();
