/*! Corporate search box (Invite Employee, Update Employee). Replaces the Group + Corporate dropdowns: nothing is loaded up front; each
 *  search of 2+ characters asks /EmployeeOperations/SearchCorporates?q=..., which reads CBT (usp_RP_EbuCorporates @Search) every time.
 *  Usage: const box = CorpSearch(host, { id, url, placeholder, onSelect(item | null) });  item = { code, name, groupId, groupName, tenant }.
 *  box.value() → the selected item; box.clear(). Strict CSP: no inline style; styles in css/corp-search.css.
 */
(() => {
    'use strict';
    const MIN = 2, DELAY = 300;
    const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; };
    const svg = d => {
        const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
        s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true'); s.setAttribute('class', 'cs-ico');
        d.forEach(p => { const path = document.createElementNS('http://www.w3.org/2000/svg', 'path'); path.setAttribute('d', p); s.append(path); });
        return s;
    };

    window.CorpSearch = function (host, { id, url, placeholder = 'Type a corporate name to search…', onSelect = () => { } }) {
        let selected = null, items = [], active = -1, timer = 0, ctrl = null, seq = 0;

        const input = el('input', 'cs-input');
        Object.assign(input, { type: 'text', id, autocomplete: 'off', spellcheck: false, placeholder });
        input.setAttribute('role', 'combobox');
        input.setAttribute('aria-autocomplete', 'list');
        input.setAttribute('aria-expanded', 'false');
        input.setAttribute('aria-controls', `${id}List`);
        const spin = el('span', 'cs-spin'); spin.hidden = true; spin.setAttribute('aria-hidden', 'true');
        const clear = el('button', 'cs-clear'); clear.type = 'button'; clear.hidden = true; clear.setAttribute('aria-label', 'Clear corporate');
        clear.append(svg(['M6 6l12 12', 'M18 6 6 18']));
        const list = el('ul', 'cs-list'); list.id = `${id}List`; list.setAttribute('role', 'listbox'); list.hidden = true;
        const field = el('div', 'cs-field');
        field.append(svg(['M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14z', 'M20 20l-4-4']), input, spin, clear);
        host.classList.add('cs');
        host.replaceChildren(field, list);

        const open = on => { list.hidden = !on; input.setAttribute('aria-expanded', String(on)); };
        const message = text => { items = []; active = -1; list.replaceChildren(el('li', 'cs-msg', text)); open(true); };

        function highlight(label, term) {
            const i = label.toLowerCase().indexOf(term.toLowerCase());
            if (!term || i < 0) return [label];
            const m = el('mark', null, label.slice(i, i + term.length));
            return [label.slice(0, i), m, label.slice(i + term.length)];
        }
        function render(term) {
            if (!items.length) { message(`No corporates match "${term}".`); return; }
            list.replaceChildren(...items.map((c, i) => {
                const li = el('li', `cs-opt${i === active ? ' is-active' : ''}`);
                li.id = `${id}-opt-${i}`; li.dataset.i = i;
                li.setAttribute('role', 'option'); li.setAttribute('aria-selected', String(selected?.code === c.code));
                const name = el('span', 'cs-name'); name.append(...highlight(c.name, term));
                li.append(name, el('span', 'cs-sub', [c.code, c.groupName].filter(Boolean).join(' · ')));
                return li;
            }));
            if (active >= 0) input.setAttribute('aria-activedescendant', `${id}-opt-${active}`); else input.removeAttribute('aria-activedescendant');
            open(true);
        }
        async function search(term) {
            ctrl?.abort(); ctrl = new AbortController();
            const mine = ++seq;
            spin.hidden = false;
            try {
                const res = await fetch(`${url}?q=${encodeURIComponent(term)}`, { credentials: 'same-origin', signal: ctrl.signal,
                    headers: { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' } });
                const json = await res.json().catch(() => null);
                if (mine !== seq) return;
                if (!json?.success) { message(json?.error?.message ?? (res.status === 401 ? 'Your session has expired. Please sign in again.' : 'Corporates could not be searched right now.')); return; }
                items = (json.data ?? []).map(c => ({ code: c.clientCode, name: c.displayName || c.clientName, groupId: c.groupId, groupName: c.groupName, tenant: c.tenantId }));
                active = items.length ? 0 : -1;
                render(term);
            } catch (e) { if (e.name !== 'AbortError' && mine === seq) message('The server could not be reached.'); }
            finally { if (mine === seq) spin.hidden = true; }
        }
        function choose(item) {
            const changed = (item?.code ?? null) !== (selected?.code ?? null);
            selected = item;
            input.value = item ? item.name : '';
            clear.hidden = !item;
            host.classList.toggle('has-value', !!item);
            open(false);
            if (changed) onSelect(item);
        }

        input.addEventListener('input', () => {
            if (selected) { selected = null; clear.hidden = true; host.classList.remove('has-value'); onSelect(null); }   // typing again drops the choice
            clearTimeout(timer); ctrl?.abort(); seq++; spin.hidden = true;
            const term = input.value.trim();
            if (term.length < MIN) { if (term) message(`Type at least ${MIN} characters.`); else open(false); return; }
            timer = setTimeout(() => search(term), DELAY);
        });
        input.addEventListener('keydown', e => {
            const n = items.length;
            if (e.key === 'ArrowDown' && n) { e.preventDefault(); active = (active + 1) % n; render(input.value.trim()); list.children[active]?.scrollIntoView({ block: 'nearest' }); }
            else if (e.key === 'ArrowUp' && n) { e.preventDefault(); active = (active - 1 + n) % n; render(input.value.trim()); list.children[active]?.scrollIntoView({ block: 'nearest' }); }
            else if (e.key === 'Enter') { if (!list.hidden && active >= 0) { e.preventDefault(); choose(items[active]); } }
            else if (e.key === 'Escape') open(false);
        });
        input.addEventListener('blur', () => setTimeout(() => { open(false); if (selected) input.value = selected.name; }, 150));
        input.addEventListener('focus', () => { if (!selected && items.length && input.value.trim().length >= MIN) open(true); });
        list.addEventListener('mousedown', e => e.preventDefault());
        list.addEventListener('click', e => { const li = e.target.closest('li[data-i]'); if (li) choose(items[Number(li.dataset.i)]); });
        clear.addEventListener('click', () => { choose(null); input.focus(); });

        return { value: () => selected, clear: () => choose(null), input };
    };
})();
