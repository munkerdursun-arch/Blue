/*
 * Résumo — site privé en LECTURE SEULE.
 *
 * Lit les réunions synchronisées par les applis iPhone/Mac dans la base iCloud
 * PRIVÉE de l'utilisateur (CloudKit JS). Rien n'est stocké sur le serveur web :
 * la page se contente d'afficher ce qu'iCloud renvoie après connexion Apple.
 *
 * SwiftData (via Core Data + CloudKit) range les enregistrements ainsi :
 *   - zone       : com.apple.coredata.cloudkit.zone
 *   - type       : CD_Meeting
 *   - champs     : CD_<nomDeLaPropriété> (ex. CD_title, CD_createdAt)
 *   - gros textes et audio : champ CD_<nom>_ckAsset (fichier à télécharger)
 */
(function () {
  'use strict';

  const ZONE = { zoneName: 'com.apple.coredata.cloudkit.zone' };
  const RECORD_TYPE = 'CD_Meeting';

  const $ = (id) => document.getElementById(id);
  const state = $('state');
  const app = $('app');
  const list = $('list');
  const detail = $('detail');
  const search = $('search');
  const moreButton = $('more');

  let db = null;
  let meetings = [];
  let continuation = null;
  let selectedId = null;

  // ------------------------------------------------------------------ utilitaires

  function escapeHTML(value) {
    return String(value ?? '')
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }

  function showState(message, isError) {
    state.hidden = false;
    state.className = 'state' + (isError ? ' error' : '');
    state.textContent = message;
  }

  function clock(seconds) {
    const total = Math.max(0, Math.floor(seconds || 0));
    const h = Math.floor(total / 3600);
    const m = Math.floor((total % 3600) / 60);
    const s = total % 60;
    const pad = (n) => String(n).padStart(2, '0');
    return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`;
  }

  function durationText(seconds) {
    const minutes = Math.round((seconds || 0) / 60);
    if (minutes < 60) return `${minutes} min`;
    return `${Math.floor(minutes / 60)} h ${String(minutes % 60).padStart(2, '0')}`;
  }

  const dateFormat = new Intl.DateTimeFormat('fr-FR', { dateStyle: 'full', timeStyle: 'short' });
  const shortDate = new Intl.DateTimeFormat('fr-FR', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });

  const FLAGS = { 'fr-FR': '🇫🇷', 'tr-TR': '🇹🇷', 'en-US': '🇬🇧', auto: '🌐' };

  function parseJSON(text, fallback) {
    try { return JSON.parse(text || ''); } catch (e) { return fallback; }
  }

  // Lit un champ CloudKit. Les gros textes peuvent être un fichier (« _ckAsset »).
  async function readString(fields, name) {
    if (fields['CD_' + name] && typeof fields['CD_' + name].value === 'string') {
      return fields['CD_' + name].value;
    }
    const asset = fields['CD_' + name + '_ckAsset'];
    if (asset && asset.value && asset.value.downloadURL) {
      try {
        const response = await fetch(asset.value.downloadURL);
        if (response.ok) return await response.text();
      } catch (e) {
        console.warn('Téléchargement impossible pour', name, e);
      }
    }
    return '';
  }

  function assetURL(fields, name) {
    const asset = fields['CD_' + name + '_ckAsset'] || fields['CD_' + name];
    return asset && asset.value && asset.value.downloadURL ? asset.value.downloadURL : null;
  }

  async function toMeeting(record) {
    const f = record.fields || {};
    const get = (name) => (f['CD_' + name] ? f['CD_' + name].value : undefined);
    const [transcriptText, segmentsJSON, summary, translatedText, followUpEmail] = await Promise.all([
      readString(f, 'transcriptText'), readString(f, 'segmentsJSON'), readString(f, 'summary'),
      readString(f, 'translatedText'), readString(f, 'followUpEmail'),
    ]);
    return {
      id: record.recordName,
      // Identifiant de la note dans l'appli (liens « #note=… »).
      uuid: (get('id') || '').toLowerCase(),
      deleted: !!get('deletedAt'),
      locked: !!get('isLocked'),
      project: get('project') || '',
      title: get('title') || 'Réunion',
      createdAt: get('createdAt') ? new Date(get('createdAt')) : null,
      duration: get('duration') || 0,
      language: get('languageCode') || 'fr-FR',
      attendees: get('attendees') || '',
      device: get('sourceDevice') || '',
      status: get('statusRaw') || 'ready',
      engine: get('engine') || '',
      transcriptText,
      segments: parseJSON(segmentsJSON, []),
      summary,
      keyPoints: parseJSON(get('keyPointsJSON'), []),
      actionItems: parseJSON(get('actionItemsJSON'), []),
      translatedText,
      followUpEmail,
      category: get('categoryRaw') || 'memo',
      tags: parseJSON(get('tagsJSON'), []),
      isFavorite: !!get('isFavorite'),
      micAudio: assetURL(f, 'micAudio'),
      systemAudio: assetURL(f, 'systemAudio'),
    };
  }

  // ------------------------------------------------------------------ CloudKit

  function configure() {
    const cfg = window.RESUMO_CONFIG;
    if (!cfg || !cfg.containerIdentifier || !cfg.apiToken || cfg.apiToken.startsWith('REMPLACE')) {
      showState('Configuration manquante : copie config.example.js en config.js et remplis-le (voir README).', true);
      return;
    }
    CloudKit.configure({
      locale: 'fr-fr',
      containers: [{
        containerIdentifier: cfg.containerIdentifier,
        apiTokenAuth: {
          apiToken: cfg.apiToken,
          persist: true,
          signInButton: { id: 'apple-sign-in-button', theme: 'black' },
          signOutButton: { id: 'apple-sign-out-button', theme: 'black' },
        },
        environment: cfg.environment || 'production',
      }],
    });

    const container = CloudKit.getDefaultContainer();
    db = container.privateCloudDatabase;

    function waitForSignIn() {
      app.hidden = true;
      showState('Connecte-toi avec ton identifiant Apple (le même que sur ton iPhone) pour voir tes réunions.');
      container.whenUserSignsIn().then(onSignedIn).catch(onError);
    }

    function onSignedIn() {
      container.whenUserSignsOut().then(waitForSignIn);
      loadMeetings(true);
    }

    container.setUpAuth()
      .then((userIdentity) => (userIdentity ? onSignedIn() : waitForSignIn()))
      .catch(onError);
  }

  function onError(error) {
    console.error(error);
    const message = (error && (error.reason || error.serverErrorCode || error.message)) || String(error);
    showState('Erreur iCloud : ' + message, true);
  }

  async function loadMeetings(reset) {
    if (reset) {
      meetings = [];
      continuation = null;
      showState('Chargement des réunions…');
    }
    try {
      const response = continuation
        ? await db.performQuery(continuation)
        : await db.performQuery(
          { recordType: RECORD_TYPE, sortBy: [{ fieldName: 'CD_createdAt', ascending: false }] },
          { zoneID: ZONE, resultsLimit: 50 },
        );
      if (response.hasErrors) throw response.errors[0];
      // Les notes de la corbeille ne sont pas affichées.
      const batch = (await Promise.all(response.records.map(toMeeting))).filter((m) => !m.deleted);
      meetings = meetings.concat(batch);
      continuation = response.moreComing ? response : null;
      moreButton.hidden = !continuation;
      state.hidden = true;
      app.hidden = false;
      renderList();
      if (!openFromHash() && !selectedId && meetings.length) select(meetings[0].id);
      if (!meetings.length) detail.innerHTML = '<p class="muted">Aucune réunion synchronisée pour le moment.</p>';
    } catch (error) {
      onError(error);
    }
  }

  // ------------------------------------------------------------------ affichage

  const CATEGORIES = {
    meeting: 'Réunion', call: 'Appel', memo: 'Mémo', idea: 'Idée',
    lecture: 'Cours', interview: 'Entretien', journal: 'Journal',
  };

  // Lien direct vers une note : https://ton-site/#note=<identifiant> (copié depuis l'appli).
  function openFromHash() {
    const match = /note=([0-9a-fA-F-]{36})/.exec(window.location.hash || '');
    if (!match) return false;
    const target = meetings.find((m) => m.uuid === match[1].toLowerCase());
    if (target) { select(target.id); return true; }
    if (continuation) { loadMeetings(false); return true; }
    return false;
  }

  function matches(meeting, query) {
    if (!query) return true;
    if (meeting.locked) return (meeting.title || '').toLocaleLowerCase('fr').includes(query.toLocaleLowerCase('fr'));
    const q = query.toLocaleLowerCase('fr');
    return [meeting.title, meeting.attendees, meeting.summary, meeting.transcriptText, meeting.tags.join(' ')]
      .some((text) => (text || '').toLocaleLowerCase('fr').includes(q));
  }

  // Les dates Swift (Codable par défaut) sont en secondes depuis le 1er janvier 2001.
  function dueText(value) {
    const date = typeof value === 'number' ? new Date((value + 978307200) * 1000) : new Date(value);
    return isNaN(date) ? '' : shortDate.format(date);
  }

  function renderList() {
    const query = search.value.trim();
    const visible = meetings.filter((m) => matches(m, query));
    list.innerHTML = visible.map((m) => `
      <li>
        <button class="item${m.id === selectedId ? ' selected' : ''}" data-id="${escapeHTML(m.id)}">
          <span class="item-title">${m.isFavorite ? '★ ' : ''}${escapeHTML(m.title)}</span>
          <span class="item-meta"><span class="chip">${escapeHTML(CATEGORIES[m.category] || m.category)}</span>${m.tags.map((t) => ` <span class="chip tag">#${escapeHTML(t)}</span>`).join('')}</span>
          <span class="item-meta">${m.createdAt ? escapeHTML(shortDate.format(m.createdAt)) : ''} · ${escapeHTML(durationText(m.duration))} ${FLAGS[m.language] || ''}</span>
          ${m.locked ? '<span class="item-summary">🔒 Note verrouillée</span>' : (m.summary ? `<span class="item-summary">${escapeHTML(m.summary)}</span>` : '')}
        </button>
      </li>`).join('') || '<li class="muted pad">Aucun résultat.</li>';
  }

  function select(id) {
    selectedId = id;
    renderList();
    const m = meetings.find((x) => x.id === id);
    if (!m) return;
    if (m.uuid && window.location.hash !== '#note=' + m.uuid) history.replaceState(null, '', '#note=' + m.uuid);
    if (m.locked) {
      // Le site n'a pas Face ID : une note verrouillée ne s'ouvre que dans l'appli.
      detail.innerHTML = `<h1>🔒 ${escapeHTML(m.title)}</h1>
        <p class="muted">Cette note est verrouillée. Ouvre-la dans Résumo sur ton iPhone ou ton Mac (Face ID).</p>`;
      return;
    }

    const keyPoints = m.keyPoints.length
      ? `<h3>Points clés</h3><ul>${m.keyPoints.map((p) => `<li>${escapeHTML(p)}</li>`).join('')}</ul>` : '';
    const tasks = m.actionItems.length
      ? `<h3>Tâches</h3><ul class="tasks">${m.actionItems.map((t) => `
          <li class="${t.done ? 'done' : ''}">${t.done ? '☑' : '☐'} ${escapeHTML(t.task)}
          ${t.owner || t.due || t.dueDate ? `<span class="muted"> — ${escapeHTML([t.owner, t.dueDate ? dueText(t.dueDate) : t.due].filter(Boolean).join(' · '))}</span>` : ''}</li>`).join('')}</ul>` : '';
    const transcript = m.segments.length
      ? m.segments.map((s) => `
          <p class="segment"><span class="speaker">${escapeHTML(s.speaker)} · ${clock(s.start)}</span>${escapeHTML(s.text)}</p>`).join('')
      : `<p class="muted">${escapeHTML(m.transcriptText || 'Aucune transcription.')}</p>`;
    const audio = [m.micAudio, m.systemAudio].filter(Boolean)
      .map((url, i) => `<label class="audio">${i === 0 ? 'Micro' : 'Participants (visio)'}<audio controls preload="none" src="${escapeHTML(url)}"></audio></label>`).join('');

    detail.innerHTML = `
      <p><span class="chip">${escapeHTML(CATEGORIES[m.category] || m.category)}</span>${m.project ? ` <span class="chip">${escapeHTML(m.project)}</span>` : ''}${m.tags.map((t) => ` <span class="chip tag">#${escapeHTML(t)}</span>`).join('')}</p>
      <h1>${m.isFavorite ? '★ ' : ''}${escapeHTML(m.title)}</h1>
      <p class="muted">${m.createdAt ? escapeHTML(dateFormat.format(m.createdAt)) : ''} · ${escapeHTML(durationText(m.duration))} · ${FLAGS[m.language] || ''} · ${escapeHTML(m.device)}</p>
      ${m.attendees ? `<p><strong>Participants :</strong> ${escapeHTML(m.attendees)}</p>` : ''}
      ${m.status === 'processing' ? '<p class="notice">Traitement en cours sur l\'appareil…</p>' : ''}
      ${audio ? `<div class="audios">${audio}</div>` : ''}
      <nav class="tabs">
        <button data-tab="summary" class="active">Résumé</button>
        <button data-tab="transcript">Transcription</button>
        ${m.translatedText ? '<button data-tab="translation">Traduction</button>' : ''}
        ${m.followUpEmail ? '<button data-tab="email">E-mail</button>' : ''}
      </nav>
      <section data-panel="summary">
        ${m.summary ? `<p>${escapeHTML(m.summary)}</p>` : '<p class="muted">Pas de résumé.</p>'}
        ${keyPoints}${tasks}
      </section>
      <section data-panel="transcript" hidden>${transcript}</section>
      <section data-panel="translation" hidden><pre>${escapeHTML(m.translatedText)}</pre></section>
      <section data-panel="email" hidden><pre>${escapeHTML(m.followUpEmail)}</pre></section>
      ${m.engine ? `<p class="muted small">Moteur : ${escapeHTML(m.engine)}</p>` : ''}`;
  }

  // ------------------------------------------------------------------ événements

  list.addEventListener('click', (event) => {
    const button = event.target.closest('button[data-id]');
    if (button) select(button.dataset.id);
  });

  detail.addEventListener('click', (event) => {
    const tab = event.target.closest('button[data-tab]');
    if (!tab) return;
    detail.querySelectorAll('.tabs button').forEach((b) => b.classList.toggle('active', b === tab));
    detail.querySelectorAll('[data-panel]').forEach((p) => { p.hidden = p.dataset.panel !== tab.dataset.tab; });
  });

  search.addEventListener('input', renderList);
  window.addEventListener('hashchange', openFromHash);
  moreButton.addEventListener('click', () => loadMeetings(false));

  window.addEventListener('cloudkitloaded', configure);
  // Si CloudKit JS était déjà chargé avant ce script.
  if (window.CloudKit && window.CloudKit.configure) configure();
})();
