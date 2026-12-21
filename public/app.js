/* Focusbloom Deep Work Ledger — progressive enhancement for the server-rendered
   pages. Everything here talks to the JSON API; all user data is written with
   textContent, never innerHTML. */

(function () {
  'use strict';

  var page = document.body.getAttribute('data-page') || '';
  var toastStack = document.querySelector('[data-toast-stack]');

  /* ---------------------------------------------------------------- utils */

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined && text !== null) node.textContent = String(text);
    return node;
  }

  function showToast(message, kind) {
    if (!toastStack || !message) return;
    var toast = el('div', 'toast', message);
    toast.setAttribute('data-kind', kind || 'info');
    toastStack.appendChild(toast);
    window.setTimeout(function () {
      if (toast.parentNode) toast.parentNode.removeChild(toast);
    }, 4200);
  }

  function api(method, path, body) {
    var options = {
      method: method,
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'Content-Type': 'application/json' }
    };
    if (method !== 'GET') options.body = JSON.stringify(body || {});
    return fetch(path, options).then(function (response) {
      if (response.status === 401 && path.indexOf('/api/auth/') !== 0) {
        window.location.assign('/login?next=' + encodeURIComponent(window.location.pathname));
        throw new Error('Signed out');
      }
      return response.json().catch(function () { return {}; }).then(function (data) {
        if (!response.ok) {
          var error = new Error(data && data.error ? data.error : 'Request failed.');
          error.status = response.status;
          error.field = (data && data.field) || '';
          throw error;
        }
        return data;
      });
    });
  }

  function clock(seconds) {
    var safe = Math.max(0, Math.round(Number(seconds) || 0));
    var minutes = Math.floor(safe / 60);
    var rest = safe % 60;
    return minutes + ':' + (rest < 10 ? '0' + rest : String(rest));
  }

  function formatHours(minutes) {
    return (Number(minutes || 0) / 60).toFixed(1);
  }

  function formatDuration(minutes) {
    var total = Math.round(Number(minutes) || 0);
    if (total <= 0) return '0m';
    var hours = Math.floor(total / 60);
    var rest = total % 60;
    if (hours === 0) return rest + 'm';
    if (rest === 0) return hours + 'h';
    return hours + 'h ' + rest + 'm';
  }

  function formatWhen(iso) {
    if (!iso) return '—';
    var parsed = new Date(iso);
    if (isNaN(parsed.getTime())) return '—';
    return parsed.toLocaleString(undefined, {
      weekday: 'short', day: 'numeric', month: 'short',
      hour: '2-digit', minute: '2-digit'
    });
  }

  function formatSecondsDuration(seconds) {
    return formatDuration(Math.round((Number(seconds) || 0) / 60));
  }

  function clearErrors(form) {
    Array.prototype.forEach.call(form.querySelectorAll('[data-error-for]'), function (node) {
      node.textContent = '';
    });
    Array.prototype.forEach.call(form.querySelectorAll('[aria-invalid]'), function (node) {
      node.removeAttribute('aria-invalid');
    });
    var summary = form.querySelector('[data-form-error]');
    if (summary) {
      summary.textContent = '';
      summary.hidden = true;
    }
  }

  function showFieldError(form, field, message) {
    var node = form.querySelector('[data-error-for="' + field + '"]');
    if (node) node.textContent = message;
    var input = form.querySelector('[name="' + field + '"]');
    if (input) input.setAttribute('aria-invalid', 'true');
  }

  function showFormError(form, message) {
    var node = form.querySelector('[data-form-error]');
    if (!node) {
      showToast(message, 'error');
      return;
    }
    node.textContent = message;
    node.hidden = false;
  }

  function setBusy(form, busy, busyLabel) {
    var button = form.querySelector('[data-submit]');
    if (!button) return;
    if (!button.getAttribute('data-idle-label')) {
      button.setAttribute('data-idle-label', button.textContent);
    }
    button.disabled = busy;
    button.textContent = busy ? (busyLabel || 'Working…') : button.getAttribute('data-idle-label');
  }

  function safeNextPath(value) {
    if (typeof value !== 'string' || value.length === 0) return '';
    if (value.charAt(0) !== '/') return '';
    if (value.charAt(1) === '/') return '';
    return value;
  }

  function targetAfterAuth() {
    var params = new URLSearchParams(window.location.search);
    return safeNextPath(params.get('next')) || '/dashboard';
  }

  /* ---------------------------------------------------------- auth screens */

  function initPasswordToggles() {
    Array.prototype.forEach.call(document.querySelectorAll('[data-toggle-password]'), function (button) {
      var input = document.getElementById(button.getAttribute('data-toggle-password'));
      if (!input) return;
      button.addEventListener('click', function () {
        var reveal = input.type === 'password';
        input.type = reveal ? 'text' : 'password';
        button.setAttribute('aria-pressed', reveal ? 'true' : 'false');
        button.textContent = reveal ? 'Hide' : 'Show';
      });
    });
  }

  function initAuthForms() {
    Array.prototype.forEach.call(document.querySelectorAll('[data-auth-form]'), function (form) {
      form.addEventListener('submit', function (event) {
        event.preventDefault();
        if (form.getAttribute('data-busy') === 'true') return;
        clearErrors(form);
        var kind = form.getAttribute('data-auth-form');
        var data = new FormData(form);
        var email = String(data.get('email') || '').trim();
        var password = String(data.get('password') || '');
        var displayName = String(data.get('display_name') || '').trim();
        var failed = false;

        if (kind === 'signup' && displayName.length < 2) {
          showFieldError(form, 'display_name', 'Use at least 2 characters.');
          failed = true;
        }
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
          showFieldError(form, 'email', 'Enter a valid email address.');
          failed = true;
        }
        if (password.length === 0) {
          showFieldError(form, 'password', 'Enter your password.');
          failed = true;
        } else if (kind === 'signup' && password.length < 8) {
          showFieldError(form, 'password', 'Use at least 8 characters.');
          failed = true;
        }
        if (failed) {
          var firstBad = form.querySelector('[aria-invalid="true"]');
          if (firstBad) firstBad.focus();
          return;
        }

        form.setAttribute('data-busy', 'true');
        setBusy(form, true, kind === 'signup' ? 'Creating account…' : 'Signing in…');
        var payload = kind === 'signup'
          ? { display_name: displayName, email: email, password: password }
          : { email: email, password: password };
        api('POST', kind === 'signup' ? '/api/auth/signup' : '/api/auth/login', payload)
          .then(function () {
            window.location.assign(targetAfterAuth());
          })
          .catch(function (error) {
            form.setAttribute('data-busy', 'false');
            setBusy(form, false);
            if (error.field) showFieldError(form, error.field, error.message);
            else showFormError(form, error.message);
          });
      });
    });

    var demoButton = document.querySelector('[data-demo-fill]');
    if (demoButton) {
      demoButton.addEventListener('click', function () {
        var form = document.querySelector('[data-auth-form="login"]');
        if (!form) return;
        form.querySelector('[name="email"]').value = 'cenius@cenius.ai';
        form.querySelector('[name="password"]').value = 'cenius';
        form.querySelector('[name="password"]').focus();
      });
    }
  }

  /* ------------------------------------------------------------- dashboard */

  function initDashboard() {
    var panel = document.querySelector('[data-timer]');
    if (!panel) return;

    var clockNode = panel.querySelector('[data-clock]');
    var captionNode = panel.querySelector('[data-caption]');
    var phasePill = panel.querySelector('[data-phase-pill]');
    var countNode = panel.querySelector('[data-interruptions]');
    var blocksNode = panel.querySelector('[data-blocks]');
    var blocksLabel = panel.querySelector('[data-blocks-label]');
    var startForm = panel.querySelector('[data-start-form]');
    var controlsHost = panel.querySelector('[data-controls]');
    var controls = {
      pause: panel.querySelector('[data-action="pause"]'),
      resume: panel.querySelector('[data-action="resume"]'),
      interrupt: panel.querySelector('[data-action="interrupt"]'),
      complete: panel.querySelector('[data-action="complete"]'),
      advance: panel.querySelector('[data-action="advance"]')
    };

    var state = null;
    var remaining = 0;
    var inFlight = false;
    var autoCompleting = false;
    var syncTimer = null;

    function sessionLabel(session) {
      if (!session) return 'this block';
      if (session.project && session.project.name) return session.project.name;
      return 'Unassigned';
    }

    function caption() {
      if (!state) return '';
      if (state.phase === 'focus' && state.session) {
        if (state.session.status === 'paused') return 'Paused. The clock is frozen until you resume.';
        return 'Focus block running on ' + sessionLabel(state.session) + '.';
      }
      if (state.phase === 'short_break') return 'Short break. Your finished block is already in the ledger.';
      if (state.phase === 'long_break') return 'Long break after four completed blocks today.';
      return 'Ready when you are. Pick a cycle, tag a project, then start a block.';
    }

    function paint() {
      if (!state) return;
      var phase = state.phase;
      var hasSession = !!state.session;
      var running = hasSession && state.session.status === 'running';
      var paused = hasSession && state.session.status === 'paused';

      clockNode.textContent = phase === 'idle'
        ? (selectedMode() === '50_10' ? '50:00' : '25:00')
        : clock(remaining);
      captionNode.textContent = caption();
      phasePill.textContent = state.phase_label;
      phasePill.setAttribute('data-phase', phase);
      phasePill.className = 'pill ' + (phase === 'focus'
        ? 'pill-focus'
        : (phase === 'idle' ? 'pill-idle' : 'pill-break'));
      countNode.textContent = hasSession ? String(state.session.interruption_count) : '0';

      var finished = state.completed_today % 4;
      Array.prototype.forEach.call(blocksNode.querySelectorAll('.block-dot'), function (dot, index) {
        dot.setAttribute('data-done', index < finished ? 'true' : 'false');
      });
      blocksLabel.textContent = state.blocks_until_long_break + ' more blocks to a 20-minute break';

      startForm.hidden = phase !== 'idle';
      controlsHost.hidden = !(running || paused || hasSession || state.phase !== 'idle');
      controls.pause.hidden = !running;
      controls.resume.hidden = !paused;
      controls.interrupt.hidden = !hasSession;
      controls.complete.hidden = !hasSession;
      controls.advance.hidden = phase !== 'short_break' && phase !== 'long_break';
    }

    function selectedMode() {
      var checked = startForm.querySelector('input[name="mode"]:checked');
      return checked ? checked.value : '25_5';
    }

    function applyTimer(next) {
      state = next;
      remaining = next.remaining_seconds;
      autoCompleting = false;
      paint();
    }

    function loadTimer() {
      return api('GET', '/api/timer').then(applyTimer).catch(function (error) {
        showToast(error.message || 'Could not load the timer.', 'error');
      });
    }

    function runAction(action) {
      if (inFlight) return;
      inFlight = true;
      Object.keys(controls).forEach(function (key) { controls[key].disabled = true; });
      api('POST', '/api/timer/' + action, {})
        .then(function (next) {
          applyTimer(next);
          if (action === 'complete') {
            showToast('Block saved to the ledger.');
            refreshLedger();
          } else if (action === 'interrupt') {
            showToast('Interruption logged.');
            refreshLedger();
          } else if (action === 'advance') {
            showToast('Break cleared — start the next block when you are ready.');
          }
        })
        .catch(function (error) {
          showToast(error.message || 'That action did not go through.', 'error');
          loadTimer();
        })
        .then(function () {
          inFlight = false;
          Object.keys(controls).forEach(function (key) { controls[key].disabled = false; });
        });
    }

    Object.keys(controls).forEach(function (key) {
      controls[key].addEventListener('click', function () { runAction(key); });
    });

    startForm.addEventListener('submit', function (event) {
      event.preventDefault();
      if (startForm.getAttribute('data-busy') === 'true') return;
      var data = new FormData(startForm);
      var projectId = Number(data.get('project_id') || 0);
      startForm.setAttribute('data-busy', 'true');
      setBusy(startForm, true, 'Starting…');
      api('POST', '/api/timer/start', {
        mode: String(data.get('mode') || '25_5'),
        project_id: isNaN(projectId) ? 0 : projectId,
        note: String(data.get('note') || '')
      })
        .then(function (next) {
          startForm.setAttribute('data-busy', 'false');
          setBusy(startForm, false);
          applyTimer(next);
          showToast('Focus block started.');
        })
        .catch(function (error) {
          startForm.setAttribute('data-busy', 'false');
          setBusy(startForm, false);
          showToast(error.message || 'Could not start the block.', 'error');
          loadTimer();
        });
    });

    Array.prototype.forEach.call(startForm.querySelectorAll('input[name="mode"]'), function (radio) {
      radio.addEventListener('change', paint);
    });

    window.setInterval(function () {
      if (!state) return;
      var phase = state.phase;
      if (phase === 'idle') return;
      var paused = state.session && state.session.status === 'paused';
      if (paused) return;
      remaining = Math.max(0, remaining - 1);
      clockNode.textContent = clock(remaining);
      if (remaining === 0) {
        if (phase === 'focus' && !autoCompleting) {
          autoCompleting = true;
          runAction('complete');
        } else if ((phase === 'short_break' || phase === 'long_break') && captionNode) {
          captionNode.textContent = 'Break over. End it to start the next block.';
        }
      }
    }, 1000);

    window.setInterval(loadTimer, 15000);

    document.addEventListener('visibilitychange', function () {
      if (!document.hidden) loadTimer();
    });

    loadTimer();

    /* ---- chart + recent blocks refresh */

    var chartProject = document.querySelector('[data-chart-project]');
    var recentHost = document.querySelector('[data-recent-sessions]');
    var chartHost = document.querySelector('[data-chart-plot]');
    var chartTotal = document.querySelector('[data-chart-total]');
    var chartCount = document.querySelector('[data-chart-count]');
    var chartCaption = document.querySelector('[data-chart-caption]');

    function projectQuery() {
      var value = chartProject ? Number(chartProject.value || 0) : 0;
      return value > 0 ? '?project_id=' + value : '';
    }

    function renderChart(stats) {
      if (!chartHost) return;
      if (chartTotal) chartTotal.textContent = formatHours(stats.total_minutes);
      if (chartCount) chartCount.textContent = String(stats.session_count);
      var peak = 0;
      var peakLabel = '';
      stats.days.forEach(function (day) {
        if (day.minutes > peak) peak = day.minutes;
      });
      stats.days.forEach(function (day) {
        if (peak > 0 && day.minutes === peak && !peakLabel) peakLabel = day.label + ' — ' + formatDuration(day.minutes);
      });
      if (chartCaption) chartCaption.textContent = peakLabel;
      chartHost.textContent = '';

      if (stats.total_minutes <= 0) {
        var empty = el('div', 'empty-state');
        empty.appendChild(el('p', 'empty-title', '→ No completed blocks in the last seven days.'));
        empty.appendChild(el('p', 'meta', 'Finish a 25/5 or 50/10 block and it lands here with its project tag.'));
        chartHost.appendChild(empty);
        return;
      }

      var body = el('div', 'chart-body');
      var rail = el('div', 'chart-axis-rail');
      var maxMinutes = Math.max(60, Math.ceil(stats.max_minutes / 30) * 30);
      [maxMinutes, Math.round(maxMinutes / 2), 0].forEach(function (value) {
        rail.appendChild(el('span', null, value === 0 ? '0' : formatHours(value) + 'h'));
      });
      body.appendChild(rail);

      var bars = el('div', 'bars');
      var today = new Date();
      var todayKey = today.getFullYear() + '-' +
        String(today.getMonth() + 1).padStart(2, '0') + '-' +
        String(today.getDate()).padStart(2, '0');
      stats.days.forEach(function (day) {
        var slot = el('div', 'bar-slot');
        slot.setAttribute('data-today', day.date === todayKey ? 'true' : 'false');
        slot.setAttribute('data-empty', day.minutes <= 0 ? 'true' : 'false');
        slot.appendChild(el('span', 'bar-value', day.minutes > 0 ? formatHours(day.minutes) : ''));
        var track = el('div', 'bar-track');
        var fill = el('div', 'bar-fill');
        var ratio = maxMinutes > 0 ? Math.min(100, (day.minutes / maxMinutes) * 100) : 0;
        fill.style.height = Math.max(ratio, day.minutes > 0 ? 2 : 1) + '%';
        fill.setAttribute('title', day.label + ': ' + formatDuration(day.minutes));
        track.appendChild(fill);
        slot.appendChild(track);
        slot.appendChild(el('span', 'bar-label', day.label));
        bars.appendChild(slot);
      });
      body.appendChild(bars);
      chartHost.appendChild(body);
    }

    function renderRecent(sessions) {
      if (!recentHost) return;
      recentHost.textContent = '';
      if (!sessions.length) {
        var empty = el('div', 'empty-state');
        empty.appendChild(el('p', 'empty-title', '→ No blocks yet.'));
        empty.appendChild(el('p', 'meta', 'Start a focus block and it appears here the moment it is finished.'));
        recentHost.appendChild(empty);
        return;
      }
      function cell(label, content, className) {
        var td = el('td', className || null);
        td.setAttribute('data-label', label);
        if (typeof content === 'string') td.textContent = content;
        else td.appendChild(content);
        return td;
      }
      var table = el('table', 'table ledger-table');
      var thead = el('thead');
      var headRow = el('tr');
      [['When', ''], ['Project', ''], ['Cycle', ''], ['Focused', 'num'],
       ['Interruptions', 'num'], ['Status', '']].forEach(function (spec) {
        var th = el('th', spec[1] || null, spec[0]);
        th.setAttribute('scope', 'col');
        headRow.appendChild(th);
      });
      thead.appendChild(headRow);
      table.appendChild(thead);
      var tbody = el('tbody');
      sessions.forEach(function (session) {
        var row = el('tr');

        var link = el('a', 'row-link', formatWhen(session.started_at));
        link.href = '/sessions/' + session.id;
        row.appendChild(cell('When', link));

        var chip = el('span', 'chip');
        var dot = el('span', 'dot');
        dot.setAttribute('aria-hidden', 'true');
        dot.style.background = session.project ? session.project.color : '#5a6471';
        chip.appendChild(dot);
        chip.appendChild(el('span', 'chip-label', session.project ? session.project.name : 'Unassigned'));
        row.appendChild(cell('Project', chip));

        row.appendChild(cell('Cycle', session.mode_label.replace(' / ', '/'), 'mono'));
        row.appendChild(cell('Focused', formatSecondsDuration(session.focused_seconds), 'num'));
        row.appendChild(cell('Interruptions', String(session.interruption_count), 'num'));

        var statusKind = session.status === 'completed'
          ? 'done'
          : (session.status === 'paused' ? 'paused' : 'focus');
        row.appendChild(cell('Status', el('span', 'pill pill-' + statusKind, session.status_label)));

        tbody.appendChild(row);
      });
      table.appendChild(tbody);
      recentHost.appendChild(table);
    }

    function refreshLedger() {
      api('GET', '/api/sessions?limit=6')
        .then(function (data) { renderRecent(data.sessions || []); })
        .catch(function () { /* the timer stays usable even if the list does not refresh */ });
      api('GET', '/api/stats/weekly' + projectQuery())
        .then(renderChart)
        .catch(function () { /* chart refresh is best effort */ });
    }

    if (chartProject) {
      chartProject.addEventListener('change', function () {
        api('GET', '/api/stats/weekly' + projectQuery()).then(renderChart).catch(function () {
          showToast('Could not load that project chart.', 'error');
        });
      });
    }
  }

  /* -------------------------------------------------------------- projects */

  function initProjects() {
    var createForm = document.querySelector('[data-project-create]');
    var editForm = document.querySelector('[data-project-edit]');
    var slideover = document.querySelector('[data-slideover]');
    var editingId = 0;
    var lastTrigger = null;

    function openSlideover(trigger) {
      if (!slideover) return;
      lastTrigger = trigger;
      slideover.hidden = false;
      slideover.setAttribute('aria-hidden', 'false');
      var nameInput = editForm.querySelector('[name="name"]');
      if (nameInput) nameInput.focus();
    }

    function closeSlideover() {
      if (!slideover) return;
      slideover.hidden = true;
      slideover.setAttribute('aria-hidden', 'true');
      if (lastTrigger && lastTrigger.focus) lastTrigger.focus();
    }

    if (createForm) {
      createForm.addEventListener('submit', function (event) {
        event.preventDefault();
        if (createForm.getAttribute('data-busy') === 'true') return;
        clearErrors(createForm);
        var data = new FormData(createForm);
        var name = String(data.get('name') || '').trim();
        var color = String(data.get('color') || '#bd9121');
        if (name.length < 1) {
          showFieldError(createForm, 'name', 'Give the project a name.');
          createForm.querySelector('[name="name"]').focus();
          return;
        }
        createForm.setAttribute('data-busy', 'true');
        setBusy(createForm, true, 'Adding…');
        api('POST', '/api/projects', { name: name, color: color })
          .then(function () {
            window.location.assign('/projects#new-project');
          })
          .catch(function (error) {
            createForm.setAttribute('data-busy', 'false');
            setBusy(createForm, false);
            if (error.field === 'name') showFieldError(createForm, 'name', error.message);
            else showFormError(createForm, error.message);
          });
      });
    }

    Array.prototype.forEach.call(document.querySelectorAll('[data-edit-project]'), function (button) {
      button.addEventListener('click', function () {
        if (!editForm) return;
        editingId = Number(button.getAttribute('data-id'));
        editForm.querySelector('[name="name"]').value = button.getAttribute('data-name') || '';
        editForm.querySelector('[name="archived"]').checked = button.getAttribute('data-archived') === '1';
        var color = button.getAttribute('data-color') || '#bd9121';
        Array.prototype.forEach.call(editForm.querySelectorAll('[name="color"]'), function (radio) {
          radio.checked = radio.value.toLowerCase() === color.toLowerCase();
        });
        clearErrors(editForm);
        openSlideover(button);
      });
    });

    if (editForm) {
      editForm.addEventListener('submit', function (event) {
        event.preventDefault();
        if (!editingId || editForm.getAttribute('data-busy') === 'true') return;
        clearErrors(editForm);
        var data = new FormData(editForm);
        var name = String(data.get('name') || '').trim();
        if (name.length < 1) {
          showFieldError(editForm, 'name', 'Give the project a name.');
          return;
        }
        editForm.setAttribute('data-busy', 'true');
        setBusy(editForm, true, 'Saving…');
        api('PATCH', '/api/projects/' + editingId, {
          name: name,
          color: String(data.get('color') || '#bd9121'),
          archived: data.get('archived') === '1'
        })
          .then(function () {
            window.location.assign('/projects');
          })
          .catch(function (error) {
            editForm.setAttribute('data-busy', 'false');
            setBusy(editForm, false);
            if (error.field === 'name') showFieldError(editForm, 'name', error.message);
            else showFormError(editForm, error.message);
          });
      });
    }

    Array.prototype.forEach.call(document.querySelectorAll('[data-slideover-close]'), function (node) {
      node.addEventListener('click', closeSlideover);
    });

    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape' && slideover && !slideover.hidden) closeSlideover();
    });

    Array.prototype.forEach.call(document.querySelectorAll('[data-archive-project]'), function (button) {
      button.addEventListener('click', function () {
        if (button.disabled) return;
        button.disabled = true;
        var archived = button.getAttribute('data-archived') === '1';
        api('PATCH', '/api/projects/' + Number(button.getAttribute('data-id')), { archived: !archived })
          .then(function () {
            window.location.assign('/projects');
          })
          .catch(function (error) {
            button.disabled = false;
            showToast(error.message || 'Could not update the project.', 'error');
          });
      });
    });

    Array.prototype.forEach.call(document.querySelectorAll('[data-delete-project]'), function (button) {
      button.addEventListener('click', function () {
        if (button.disabled) return;
        var name = button.getAttribute('data-name') || 'this project';
        var confirmed = window.confirm(
          'Delete "' + name + '"?\n\nIts blocks stay in the ledger as Unassigned, with their focused minutes intact.'
        );
        if (!confirmed) return;
        button.disabled = true;
        api('DELETE', '/api/projects/' + Number(button.getAttribute('data-id')))
          .then(function () {
            window.location.assign('/projects');
          })
          .catch(function (error) {
            button.disabled = false;
            showToast(error.message || 'Could not delete the project.', 'error');
          });
      });
    });
  }

  /* ----------------------------------------------------------------- boot */

  initPasswordToggles();
  initAuthForms();
  if (page === 'dashboard') initDashboard();
  if (page === 'projects') initProjects();
})();
