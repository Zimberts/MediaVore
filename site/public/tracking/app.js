
    // State
    let currentCases = JSON.parse(JSON.stringify(SNAPSHOT_CASES));
    let currentStandalonePrs = JSON.parse(JSON.stringify(SNAPSHOT_STANDALONE_PRS));
    // Non-version tag filter ('ALL' = none). Version labels are not stored here:
    // they are driven by #filter-version, which opens on the current version, so
    // at load the active chip is the current version, not « Tous les tags ».
    let activeTag = 'ALL';
    // Home view is the graph on the current version. The chosen view is persisted.
    let currentView = localStorage.getItem('mediavore_tracking_view') === 'cards'
      || localStorage.getItem('mediavore_tracking_view') === 'table'
      ? localStorage.getItem('mediavore_tracking_view')
      : 'graph';
    let autoRefreshTimer = null;
    let selectableTags = [];

    // Live-sync state (incremental fetch)
    let apiCallCount = 0;
    let historyRunning = false;
    let historySince = null;
    let pendingStaleCount = 0;
    let versionFilterTouched = false;

    // Graph state
    let graphPreset = 'version';
    let graphScale = 0.95;
    let graphPanX = 60;
    let graphPanY = 80;
    let isDragging = false;
    let dragStartX = 0;
    let dragStartY = 0;
    let selectedIssueNumber = null;
    let criticalPathActive = false;
    const nodeCoords = new Map();
    let currentLayersMap = new Map();

    const NODE_WIDTH = 280;
    const NODE_HEIGHT = 114;
    const NODE_GAP_Y = 145;
    const LAYER_GAP_X = 360;

    // ============================================================
    // THEME MANAGEMENT (system / light / dark)
    // ============================================================
    function setTheme(themeMode) {
      localStorage.setItem('mediavore_theme_pref', themeMode);
      applyTheme(themeMode);
      const label = themeMode === 'system' ? 'Système' : (themeMode === 'light' ? 'Clair' : 'Sombre');
      showToast(`Thème activé : ${label}`, themeMode === 'light' ? '☀️' : (themeMode === 'dark' ? '🌙' : '💻'));
    }

    function applyTheme(themeMode) {
      document.querySelectorAll('.theme-btn').forEach(btn => btn.classList.remove('active'));
      const activeBtn = document.getElementById('theme-btn-' + themeMode);
      if (activeBtn) activeBtn.classList.add('active');

      let effectiveTheme = themeMode;
      if (themeMode === 'system') {
        const prefersDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
        effectiveTheme = prefersDark ? 'dark' : 'light';
      }

      if (effectiveTheme === 'light') {
        document.documentElement.setAttribute('data-theme', 'light');
      } else {
        document.documentElement.setAttribute('data-theme', 'dark');
      }

      if (currentView === 'graph') {
        renderGraph();
      }
    }

    // Toast helper
    function showToast(msg, icon = '⚡') {
      const t = document.getElementById('toast');
      document.getElementById('toast-icon').innerText = icon;
      document.getElementById('toast-message').innerText = msg;
      t.classList.add('show');
      setTimeout(() => t.classList.remove('show'), 3500);
    }

    // ============================================================
    // EPICS (tracking issues: they implement nothing, no PR expected)
    // ============================================================
    const EPIC_LABEL = 'epic';
    function isEpic(c) {
      if (!c || c.type === 'standalone_pr') return false;
      return (c.labels || []).includes(EPIC_LABEL) || /\bepic\b/i.test(c.title || '');
    }

    // Sub-issues carry "Epic : #N": the old parser read it as a child -> epic dependency,
    // so the epic showed up as a prerequisite. The right direction is epic -> child (the
    // epic is done when its children are). Each case is normalized only once (flag kept
    // in the cache), which makes the operation idempotent.
    function normalizeEpicLinks() {
      const map = {};
      currentCases.forEach(c => { map[c.effectiveNumber] = c; });
      // Two passes: decide every inversion on the original dependencies, then apply
      // them (otherwise a link inverted towards a parent epic would be inverted again).
      const moves = [];
      const todo = currentCases.filter(c => !c.epicLinksNormalized);
      const keeps = todo.map(c => (c.deps || []).filter(d => {
        const parent = map[d];
        if (parent && isEpic(parent) && parent !== c) { moves.push([parent, c.effectiveNumber]); return false; }
        return true;
      }));
      todo.forEach((c, i) => { c.deps = keeps[i]; c.epicLinksNormalized = true; });
      moves.forEach(([parent, child]) => {
        parent.deps = parent.deps || [];
        if (!parent.deps.includes(child)) parent.deps.push(child);
      });
    }

    function relinkDependents() {
      normalizeEpicLinks();
      const caseMap = {};
      currentCases.forEach(c => { caseMap[c.effectiveNumber] = c; c.dependents = []; });
      currentCases.forEach(c => {
        (c.deps || []).forEach(d => {
          if (caseMap[d] && !caseMap[d].dependents.includes(c.effectiveNumber)) caseMap[d].dependents.push(c.effectiveNumber);
        });
      });
    }

    // ============================================================
    // TAGS SYSTEM
    // ============================================================
    function extractAllTags() {
      const tagCounts = {};
      currentCases.forEach(c => {
        (c.labels || []).forEach(lbl => {
          tagCounts[lbl] = (tagCounts[lbl] || 0) + 1;
        });
      });
      return tagCounts;
    }

    function renderTags() {
      const container = document.getElementById('tags-container');
      const counts = extractAllTags();

      // Version labels first (newest first, dynamically), then the remaining
      // popular tags, then by descending count.
      const popular = ['PR Directe', 'bug', 'enhancement', 'P1', 'P2', 'P3', 'dart', 'release'];
      const versionSet = new Set(TrackingSyncCore.versionLabels(currentCases));
      const versionTags = Object.keys(counts).filter(t => versionSet.has(t));
      const otherTags = Object.keys(counts).filter(t => !versionSet.has(t));
      versionTags.sort((a, b) => TrackingSyncCore.compareSemver(b, a));
      otherTags.sort((a, b) => {
        const idxA = popular.indexOf(a);
        const idxB = popular.indexOf(b);
        if (idxA !== -1 && idxB !== -1) return idxA - idxB;
        if (idxA !== -1) return -1;
        if (idxB !== -1) return 1;
        return counts[b] - counts[a];
      });
      const sortedTags = [...versionTags, ...otherTags];

      const activeChips = TrackingSyncCore.activeTagChips(
        activeTag, document.getElementById('filter-version')?.value || 'ALL');
      let html = `
        <div class="tag-chip ${activeChips.has('ALL') ? 'active' : ''}" onclick="selectTagAt(0)">
          🏷️ Tous les tags <span class="count">${currentCases.length}</span>
        </div>
      `;

      selectableTags = ['ALL', ...sortedTags];

      sortedTags.forEach((tag, index) => {
        const count = counts[tag];
        const isActive = activeChips.has(tag);
        html += `
          <div class="tag-chip ${isActive ? 'active' : ''}" onclick="selectTagAt(${index + 1})">
            ${escapeXml(tag)} <span class="count">${count}</span>
          </div>
        `;
      });

      container.innerHTML = html;
    }

    function selectTagAt(index) {
      selectTag(selectableTags[index] !== undefined ? selectableTags[index] : 'ALL');
    }

    function selectTag(tag) {
      const versionSelect = document.getElementById('filter-version');
      const isVersion = TrackingSyncCore.versionLabels(currentCases).includes(tag);
      if (tag === 'ALL') {
        // « Tous les tags »: clear the tag and show every version.
        activeTag = 'ALL';
        if (versionSelect) versionSelect.value = 'ALL';
        versionFilterTouched = true;
      } else if (isVersion) {
        // A version chip drives the version select (no double filtering).
        if (versionSelect) versionSelect.value = tag;
        versionFilterTouched = true;
      } else {
        // Another tag combines with the selected version.
        activeTag = tag;
      }
      renderTags();
      // Sync graph preset button
      document.querySelectorAll('.graph-preset-group button').forEach(btn => btn.classList.remove('active'));
      if (tag === 'ALL') {
        document.getElementById('btn-preset-all')?.classList.add('active');
        graphPreset = 'all';
      } else if (isVersion) {
        document.getElementById('btn-preset-version')?.classList.add('active');
        graphPreset = 'version';
      } else {
        document.getElementById('btn-preset-tag')?.classList.add('active');
        graphPreset = 'tag';
      }
      applyFilters();
      if (tag === 'ALL') maybeLoadHistory();
    }

    function onVersionFilterChange() {
      versionFilterTouched = true;
      renderTags();
      applyFilters();
      // "Toutes les versions" needs the closed history: load it on demand.
      maybeLoadHistory();
    }

    // Rebuild #filter-version from the version labels of the current cases:
    // "Toutes les versions", then one option per version label (newest first),
    // the current version marked « (en cours) ». The user's choice is preserved
    // across rebuilds; until the user interacts, the current version is tracked
    // automatically.
    function renderVersionSelect() {
      const sel = document.getElementById('filter-version');
      if (!sel) return;
      const labels = TrackingSyncCore.versionLabels(currentCases);
      const current = TrackingSyncCore.currentVersion(currentCases, SNAPSHOT_RELEASED_VERSION);
      const chosen = sel.value;
      let html = '<option value="ALL">Toutes les versions</option>';
      labels.forEach(l => {
        const suffix = l === current ? ' (en cours)' : '';
        html += `<option value="${escapeXml(l)}">${escapeXml(l)}${suffix}</option>`;
      });
      sel.innerHTML = html;
      if (!versionFilterTouched) {
        sel.value = current || 'ALL';
      } else {
        // "ALL" (Toutes les versions) is a real choice: keep it across rebuilds
        // (triggered by the on-demand history load); otherwise restore the
        // chosen label if it still exists, else fall back to the current version.
        sel.value = (chosen === 'ALL' || labels.includes(chosen)) ? chosen : (current || 'ALL');
      }
    }

    function onIssueStateFilterChange() {
      const issueState = document.getElementById('filter-issue-state')?.value;
      const toggle = document.getElementById('toggle-hide-closed-prs');
      if (toggle) {
        if (issueState === 'CLOSED') {
          toggle.checked = true;
        }
      }
      applyFilters();
      // Closed issues are not fetched during the light sync: load them on demand.
      maybeLoadHistory();
    }

    // ============================================================
    // FILTERING & METRICS
    // ============================================================
    function getFilteredCases() {
      const search = (document.getElementById('search-input')?.value || '').toLowerCase().trim();
      const issueState = document.getElementById('filter-issue-state')?.value || 'OPEN';
      const prPresence = document.getElementById('filter-pr-presence')?.value || 'ALL';
      const ciStatus = document.getElementById('filter-ci-status')?.value || 'ALL';
      const versionFilter = document.getElementById('filter-version')?.value || 'ALL';

      return currentCases.filter(c => {
        // Tag filter
        if (activeTag !== 'ALL') {
          if (!(c.labels || []).includes(activeTag)) return false;
        }

        // Version filter (vX.Y.Z label; "ALL" = every version)
        if (versionFilter !== 'ALL') {
          if (!(c.labels || []).includes(versionFilter)) return false;
        }

        // Issue State filter
        if (issueState !== 'ALL') {
          if (c.state !== issueState) return false;
        }

        // PR Presence / State filter
        if (prPresence === 'STANDALONE_PR') {
          if (c.type !== 'standalone_pr') return false;
        } else if (prPresence === 'WITH_PR') {
          if (!c.hasPr || c.type === 'standalone_pr') return false;
        } else if (prPresence === 'NO_PR') {
          if (c.hasPr || isEpic(c)) return false;
        } else if (prPresence === 'EPIC') {
          if (!isEpic(c)) return false;
        } else if (prPresence === 'MERGED') {
          if (!c.prs || !c.prs.some(p => p.state === 'MERGED')) return false;
        } else if (prPresence === 'OPEN_PR') {
          if (!c.prs || !c.prs.some(p => p.state === 'OPEN')) return false;
        } else if (prPresence === 'NOT_MERGED') {
          // Open PR OR closed without merge (work still in progress)
          if (!c.prs || !c.prs.some(p => p.state !== 'MERGED')) return false;
        } else if (prPresence === 'APPROVED') {
          if (!c.prs || !c.prs.some(p => p.state === 'OPEN' && p.reviewDecision === 'APPROVED')) return false;
        } else if (prPresence === 'CHANGES_REQUESTED') {
          if (!c.prs || !c.prs.some(p => p.state === 'OPEN' && p.reviewDecision === 'CHANGES_REQUESTED')) return false;
        } else if (prPresence === 'REVIEW_PENDING') {
          if (!c.prs || !c.prs.some(p => p.state === 'OPEN' && !p.isDraft && p.reviewDecision !== 'APPROVED')) return false;
        }

        // CI Status filter
        if (ciStatus !== 'ALL') {
          if (!c.prs || !c.prs.some(p => p.ciStatus === ciStatus)) return false;
        }

        // Text search
        if (search) {
          const numStr = (c.issueNumber != null ? c.issueNumber.toString() : (c.prNumber != null ? c.prNumber.toString() : ''));
          const matchNum = numStr.includes(search);
          const matchTitle = (c.title || '').toLowerCase().includes(search);
          const matchLabels = (c.labels || []).some(l => l.toLowerCase().includes(search));
          const matchPr = (c.prs || []).some(p => 
            (p.number != null && p.number.toString().includes(search)) || 
            (p.branch || '').toLowerCase().includes(search) ||
            (p.title || '').toLowerCase().includes(search)
          );
          if (!matchNum && !matchTitle && !matchLabels && !matchPr) return false;
        }

        return true;
      });
    }

    function updateKPIs(casesList = currentCases) {
      const totalGlobal = currentCases.length;
      const totalFiltered = casesList.length;
      const isFiltered = totalFiltered !== totalGlobal;

      const closedIssues = casesList.filter(c => c.state === 'CLOSED').length;
      const openIssues = totalFiltered - closedIssues;

      let totalPrCount = 0;
      let mergedPrCount = 0;
      let passCiCount = 0;
      let casesWithPr = 0;

      casesList.forEach(c => {
        if (c.hasPr && c.prs) {
          casesWithPr++;
          c.prs.forEach(p => {
            totalPrCount++;
            if (p.state === 'MERGED') mergedPrCount++;
            if (p.ciStatus === 'SUCCESS') passCiCount++;
          });
        }
      });

      document.getElementById('kpi-issues').innerText = isFiltered
        ? `${totalFiltered} (${openIssues} ouv.) / ${totalGlobal}`
        : `${totalFiltered} (${openIssues} ouv.)`;
      document.getElementById('kpi-prs').innerText = `${totalPrCount} (${mergedPrCount} merg.)`;
      document.getElementById('kpi-ci-pass').innerText = `${passCiCount} ✅`;
      
      const covBase = casesList.filter(c => !isEpic(c)).length; // epics have no PR
      const covPct = covBase > 0 ? Math.round((casesWithPr / covBase) * 100) : 0;
      document.getElementById('kpi-coverage').innerText = `${covPct}% (${casesWithPr}/${covBase})`;
    }

    function handleSearch() {
      applyFilters();
    }

    function applyFilters() {
      const filtered = getFilteredCases();
      updateKPIs(filtered);

      document.getElementById('filtered-count-readout').innerText = `${filtered.length} case(s) affichée(s) sur ${currentCases.length}`;

      if (currentView === 'cards') {
        renderCards(filtered);
      } else if (currentView === 'graph') {
        renderGraph();
      } else if (currentView === 'table') {
        renderTable(filtered);
      }
    }

    // ============================================================
    // RENDER: UNIFIED CASES GRID
    // ============================================================
    function renderCards(casesList) {
      const container = document.getElementById('cases-grid-container');
      if (casesList.length === 0) {
        container.innerHTML = `
          <div style="grid-column: 1/-1; text-align: center; padding: 60px; color: var(--text-dim);">
            <h3>Aucune case ne correspond aux filtres sélectionnés</h3>
            <p style="margin-top: 8px;">Essayez de réinitialiser la recherche ou de choisir un autre tag.</p>
          </div>
        `;
        return;
      }

      const hideClosedPrs = document.getElementById('toggle-hide-closed-prs')?.checked || (document.getElementById('filter-issue-state')?.value === 'CLOSED');

      let html = '';
      casesList.forEach(c => {
        const isStandalone = c.type === 'standalone_pr';
        const isClosed = c.state === 'CLOSED' || (isStandalone && c.primaryPr && (c.primaryPr.state === 'MERGED' || c.primaryPr.state === 'CLOSED'));
        const primaryPr = c.primaryPr;
        const prState = primaryPr ? primaryPr.state : null;
        const ciStatus = primaryPr ? primaryPr.ciStatus : 'NONE';
        const shouldHidePr = !isStandalone && isClosed && hideClosedPrs;

        let cardStateClass = 'state-open';
        if (isStandalone) {
          cardStateClass = prState === 'MERGED' ? 'state-closed-merged' : (prState === 'OPEN' ? 'state-open' : 'state-no-pr');
        } else {
          if (isClosed && prState === 'MERGED') cardStateClass = 'state-closed-merged';
          else if (ciStatus === 'FAILURE') cardStateClass = 'state-ci-fail';
          else if (!c.hasPr && !isEpic(c)) cardStateClass = 'state-no-pr';
        }

        const issueBadge = isClosed 
          ? `<span class="status-badge badge-closed">🟣 Fermée</span>` 
          : `<span class="status-badge badge-open">🟢 Ouverte</span>`;

        const tagsHtml = (c.labels || []).slice(0, 4).map(lbl => {
          let cls = 'mini-tag';
          if (lbl.startsWith('v1.')) cls += ' version';
          else if (lbl === 'bug') cls += ' bug';
          else if (lbl === 'enhancement') cls += ' enhancement';
          else if (lbl === 'PR Directe') cls += ' version';
          return `<span class="${cls}">${escapeXml(lbl)}</span>`;
        }).join('');

        let upperDeckHtml = '';
        if (isStandalone) {
          const prBadge = prState === 'MERGED' 
            ? `<span class="status-badge badge-merged">🟣 Fusionnée</span>`
            : (prState === 'OPEN' 
                ? (primaryPr && primaryPr.isDraft ? `<span class="status-badge badge-none">⚪ Brouillon</span>` : `<span class="status-badge badge-open">🟢 Ouverte</span>`)
                : `<span class="status-badge badge-none">🔴 Fermée</span>`);

          upperDeckHtml = `
            <div class="deck-issue" onclick="openInspector('${c.id}')" style="background: linear-gradient(180deg, rgba(168, 85, 247, 0.09) 0%, rgba(13, 18, 29, 0) 100%);">
              <div class="deck-issue-header">
                <span class="issue-num-badge" style="color: var(--accent-purple); border-color: rgba(168, 85, 247, 0.4); background: rgba(168, 85, 247, 0.15);">
                  <svg width="14" height="14" viewBox="0 0 16 16" fill="currentColor"><path d="M7.177 3.073L9.573.677A.25.25 0 0110 .854v4.792a.25.25 0 01-.427.177L7.177 3.427a.25.25 0 010-.354zM3.75 2.5a.75.75 0 100 1.5.75.75 0 000-1.5zm-2.25.75a2.25 2.25 0 113 2.122v5.256a2.251 2.251 0 11-1.5 0V5.372A2.25 2.25 0 011.5 3.25zM11 2.5h-1V4h1a1 1 0 011 1v5.628a2.251 2.251 0 101.5 0V5A2.5 2.5 0 0011 2.5z"></path></svg>
                  <a href="${escapeXml(safeUrl(primaryPr ? primaryPr.url : c.url))}" target="_blank" onclick="event.stopPropagation()">PR Directe #${c.prNumber}</a>
                </span>
                ${prBadge}
              </div>
              <div class="deck-issue-title" title="${escapeXml(c.title)}">${escapeXml(c.title)}</div>
              <div class="deck-issue-tags">${tagsHtml}</div>
            </div>
          `;
        } else {
          upperDeckHtml = `
            <div class="deck-issue" onclick="openInspector('${c.id}')">
              <div class="deck-issue-header">
                <span class="issue-num-badge">
                  <svg width="14" height="14" viewBox="0 0 16 16" fill="currentColor"><path d="M8 9.5a1.5 1.5 0 100-3 1.5 1.5 0 000 3z"></path><path fill-rule="evenodd" d="M8 0a8 8 0 100 16A8 8 0 008 0zM1.5 8a6.5 6.5 0 1113 0 6.5 6.5 0 01-13 0z"></path></svg>
                  <a href="${escapeXml(safeUrl(c.url))}" target="_blank" onclick="event.stopPropagation()">Issue #${c.issueNumber}</a>
                </span>
                ${issueBadge}
              </div>
              <div class="deck-issue-title" title="${escapeXml(c.title)}">${escapeXml(c.title)}</div>
              <div class="deck-issue-tags">${tagsHtml}</div>
            </div>
          `;
        }

        let prDeckHtml = '';
        if (isStandalone && primaryPr) {
          let ciBadge = '';
          if (primaryPr.ciStatus === 'SUCCESS') {
            ciBadge = `<span class="status-badge badge-ci-pass" title="Tous les tests sont passés">✅ CI Pass</span>`;
          } else if (primaryPr.ciStatus === 'FAILURE') {
            ciBadge = `<span class="status-badge badge-ci-fail" title="Au moins un test a échoué">❌ CI Fail</span>`;
          } else if (primaryPr.ciStatus === 'IN_PROGRESS') {
            ciBadge = `<span class="status-badge badge-ci-running" title="Tests en cours d'exécution">⏳ CI En cours</span>`;
          } else {
            ciBadge = `<span class="status-badge badge-none">⚪ Aucune CI</span>`;
          }
          if (primaryPr.state === 'OPEN' && primaryPr.reviewDecision === 'APPROVED') {
            ciBadge += ` <span class="status-badge badge-ci-pass" title="Approuvée : ${escapeXml((primaryPr.approvedBy || []).join(', '))}">👍 Approuvée</span>`;
          } else if (primaryPr.state === 'OPEN' && primaryPr.reviewDecision === 'CHANGES_REQUESTED') {
            ciBadge += ` <span class="status-badge badge-ci-fail" title="Changements demandés">🔁 Changements</span>`;
          }

          const checksCount = (primaryPr.checks || []).length;
          const checksOk = (primaryPr.checks || []).filter(k => ['SUCCESS', 'NEUTRAL', 'SKIPPED'].includes(k.conclusion)).length;
          const checksSummary = checksCount > 0 
            ? `<span class="checks-summary">${checksOk === checksCount ? '✓' : '✗'} ${checksOk}/${checksCount} check${checksCount > 1 ? 's' : ''}</span>`
            : '';

          prDeckHtml = `
            <div class="deck-pr" onclick="openInspector('${c.id}')">
              <div class="deck-pr-header">
                <div class="pr-num-branch">
                  <span class="pr-branch" title="${escapeXml(primaryPr.branch)}">🌿 ${escapeXml(primaryPr.branch || 'main')}</span>
                </div>
                <div class="deck-pr-badges">
                  ${ciBadge}
                </div>
              </div>
              <div style="display: flex; justify-content: space-between; align-items: center; margin-top: 6px;">
                ${checksSummary}
                <span style="font-size: 11px; color: var(--accent-cyan); font-weight: 600;">Détails CI ➔</span>
              </div>
            </div>
          `;
        } else if (shouldHidePr) {
          prDeckHtml = `
            <div style="padding: 10px 16px; background: var(--bg-card-inner); display: flex; justify-content: space-between; align-items: center; font-size: 11.5px; color: var(--text-dim); cursor: pointer;" onclick="openInspector('${c.id}')">
              <span>🙈 PR ${primaryPr ? '#' + primaryPr.number : ''} masquée (issue close)</span>
              <span style="color: var(--accent-cyan); font-weight: 600;">Détails ➔</span>
            </div>
          `;
        } else if (c.hasPr && primaryPr) {
          let prBadge = '';
          if (primaryPr.state === 'MERGED') {
            prBadge = `<span class="status-badge badge-merged">🟣 Fusionnée</span>`;
          } else if (primaryPr.state === 'OPEN') {
            prBadge = primaryPr.isDraft 
              ? `<span class="status-badge badge-none">⚪ Brouillon</span>` 
              : `<span class="status-badge badge-open">🟢 Ouverte</span>`;
          } else {
            prBadge = `<span class="status-badge badge-none">🔴 Fermée</span>`;
          }

          let ciBadge = '';
          if (primaryPr.ciStatus === 'SUCCESS') {
            ciBadge = `<span class="status-badge badge-ci-pass" title="Tous les tests sont passés">✅ CI Pass</span>`;
          } else if (primaryPr.ciStatus === 'FAILURE') {
            ciBadge = `<span class="status-badge badge-ci-fail" title="Au moins un test a échoué">❌ CI Fail</span>`;
          } else if (primaryPr.ciStatus === 'IN_PROGRESS') {
            ciBadge = `<span class="status-badge badge-ci-running" title="Tests en cours d'exécution">⏳ CI En cours</span>`;
          } else {
            ciBadge = `<span class="status-badge badge-none">⚪ Aucune CI</span>`;
          }
          if (primaryPr.state === 'OPEN' && primaryPr.reviewDecision === 'APPROVED') {
            ciBadge += ` <span class="status-badge badge-ci-pass" title="Approuvée : ${escapeXml((primaryPr.approvedBy || []).join(', '))}">👍 Approuvée</span>`;
          } else if (primaryPr.state === 'OPEN' && primaryPr.reviewDecision === 'CHANGES_REQUESTED') {
            ciBadge += ` <span class="status-badge badge-ci-fail" title="Changements demandés">🔁 Changements</span>`;
          }

          const checksCount = (primaryPr.checks || []).length;
          const checksOk = (primaryPr.checks || []).filter(k => ['SUCCESS', 'NEUTRAL', 'SKIPPED'].includes(k.conclusion)).length;
          const checksSummary = checksCount > 0 
            ? `<span class="checks-summary">${checksOk === checksCount ? '✓' : '✗'} ${checksOk}/${checksCount} check${checksCount > 1 ? 's' : ''}</span>`
            : '';

          prDeckHtml = `
            <div class="deck-pr" onclick="openInspector('${c.id}')">
              <div class="deck-pr-header">
                <div class="pr-num-branch">
                  <span class="pr-num">
                    <svg width="14" height="14" viewBox="0 0 16 16" fill="currentColor"><path d="M7.177 3.073L9.573.677A.25.25 0 0110 .854v4.792a.25.25 0 01-.427.177L7.177 3.427a.25.25 0 010-.354zM3.75 2.5a.75.75 0 100 1.5.75.75 0 000-1.5zm-2.25.75a2.25 2.25 0 113 2.122v5.256a2.251 2.251 0 11-1.5 0V5.372A2.25 2.25 0 011.5 3.25zM11 2.5h-1V4h1a1 1 0 011 1v5.628a2.251 2.251 0 101.5 0V5A2.5 2.5 0 0011 2.5z"></path></svg>
                    <a href="${escapeXml(safeUrl(primaryPr.url))}" target="_blank" onclick="event.stopPropagation()">PR #${primaryPr.number}</a>
                  </span>
                  <span class="pr-branch" title="${escapeXml(primaryPr.branch)}">🌿 ${escapeXml(primaryPr.branch || 'branche inconnue')}</span>
                </div>
                <div class="deck-pr-badges">
                  ${prBadge}
                  ${ciBadge}
                </div>
              </div>
              <div style="display: flex; justify-content: space-between; align-items: center;">
                ${checksSummary}
                <span style="font-size: 11px; color: var(--accent-cyan);">Détails ➔</span>
              </div>
            </div>
          `;
        } else if (isEpic(c)) {
          const kids = (c.deps || []).map(d => currentCases.find(x => x.effectiveNumber === d)).filter(Boolean);
          const done = kids.filter(k => k.state === 'CLOSED').length;
          prDeckHtml = `
            <div class="deck-no-pr">
              <div class="no-pr-label">
                <span>📦 Epic de suivi : pas de PR attendue</span>
              </div>
              <div style="font-size: 12px; color: var(--text-dim); margin: 6px 0;">
                Sous-issues fermées : <strong>${done}/${kids.length}</strong>
              </div>
              <div style="display: flex; justify-content: flex-end;">
                <a href="${escapeXml(safeUrl(c.url))}" target="_blank" class="btn" style="padding: 3px 8px; font-size: 11px;">Ouvrir Issue ↗</a>
              </div>
            </div>
          `;
        } else {
          prDeckHtml = `
            <div class="deck-no-pr">
              <div class="no-pr-label">
                <span>⚪ Aucune PR associée</span>
              </div>
              <div class="suggested-branch-box">
                <span class="suggested-branch-code" title="${escapeXml(c.suggestedBranch)}">${escapeXml(c.suggestedBranch)}</span>
                <button class="btn-copy-branch" data-branch="${escapeXml(c.suggestedBranch)}" onclick="copyToClipboard(this.dataset.branch)" title="Copier le nom de la branche">📋</button>
              </div>
              <div style="display: flex; justify-content: flex-end;">
                <a href="${escapeXml(safeUrl(c.url))}" target="_blank" class="btn" style="padding: 3px 8px; font-size: 11px;">Ouvrir Issue ↗</a>
              </div>
            </div>
          `;
        }

        const dividerText = isStandalone
          ? '🔗 BRANCHE & CI DIRECTE'
          : (shouldHidePr ? '🔒 ISSUE TERMINÉE (PR MASQUÉE)' : (c.hasPr ? '🔗 PULL REQUEST & CI' : (isEpic(c) ? '📦 EPIC' : '⚡ STATUT DU DÉVELOPPEMENT')));

        html += `
          <div class="case-card ${cardStateClass}" id="card-${c.id}">
            ${upperDeckHtml}

            <div class="card-divider">
              ${dividerText}
            </div>

            ${prDeckHtml}
          </div>
        `;
      });

      container.innerHTML = html;
    }

    // ============================================================
    // RENDER: TABLE VIEW
    // ============================================================
    function renderTable(casesList) {
      const tbody = document.getElementById('table-body');
      const hideClosedPrs = document.getElementById('toggle-hide-closed-prs')?.checked || (document.getElementById('filter-issue-state')?.value === 'CLOSED');
      let html = '';

      casesList.forEach(c => {
        const isStandalone = c.type === 'standalone_pr';
        const isClosed = c.state === 'CLOSED' || (isStandalone && c.primaryPr && (c.primaryPr.state === 'MERGED' || c.primaryPr.state === 'CLOSED'));
        const primaryPr = c.primaryPr;
        const shouldHidePr = !isStandalone && isClosed && hideClosedPrs;
        
        let issueCol = '';
        let issueBadge = '';
        let prCol = '<span style="color: var(--text-dim);">Aucune</span>';
        let prBadge = '<span class="status-badge badge-none">—</span>';
        let ciBadge = '<span class="status-badge badge-none">—</span>';

        if (isStandalone) {
          issueCol = '<span style="color: var(--accent-purple); font-weight: 700; font-size: 11.5px;">🔀 PR Directe</span>';
          issueBadge = '<span class="status-badge badge-none" style="opacity: 0.7;">Sans issue</span>';
          if (primaryPr) {
            prCol = `<a href="${escapeXml(safeUrl(primaryPr.url))}" target="_blank" style="color: var(--accent-purple); font-weight: 700; text-decoration: none;">#${primaryPr.number}</a> <span style="font-size: 11px; color: var(--text-dim); font-family: monospace;">(${escapeXml(primaryPr.branch)})</span>`;
            if (primaryPr.state === 'MERGED') prBadge = `<span class="status-badge badge-merged">🟣 Fusionnée</span>`;
            else if (primaryPr.state === 'OPEN') prBadge = `<span class="status-badge badge-open">🟢 Ouverte</span>`;
            else prBadge = `<span class="status-badge badge-none">🔴 Fermée</span>`;

            if (primaryPr.ciStatus === 'SUCCESS') ciBadge = `<span class="status-badge badge-ci-pass">✅ Pass</span>`;
            else if (primaryPr.ciStatus === 'FAILURE') ciBadge = `<span class="status-badge badge-ci-fail">❌ Fail</span>`;
            else if (primaryPr.ciStatus === 'IN_PROGRESS') ciBadge = `<span class="status-badge badge-ci-running">⏳ En cours</span>`;
          }
        } else {
          issueCol = `<span style="font-weight: 700; color: var(--accent-cyan);">#${c.issueNumber}</span>`;
          issueBadge = isClosed 
            ? `<span class="status-badge badge-closed">🟣 Fermée</span>` 
            : `<span class="status-badge badge-open">🟢 Ouverte</span>`;

          if (shouldHidePr && primaryPr) {
            prCol = `<span style="color: var(--text-dim); font-size: 11px;">🙈 PR #${primaryPr.number} masquée</span>`;
            prBadge = `<span class="status-badge badge-none">—</span>`;
            ciBadge = `<span class="status-badge badge-none">—</span>`;
          } else if (primaryPr) {
            prCol = `<a href="${escapeXml(safeUrl(primaryPr.url))}" target="_blank" style="color: var(--accent-purple); font-weight: 700; text-decoration: none;">#${primaryPr.number}</a> <span style="font-size: 11px; color: var(--text-dim); font-family: monospace;">(${escapeXml(primaryPr.branch)})</span>`;
            if (primaryPr.state === 'MERGED') prBadge = `<span class="status-badge badge-merged">🟣 Fusionnée</span>`;
            else if (primaryPr.state === 'OPEN') prBadge = `<span class="status-badge badge-open">🟢 Ouverte</span>`;
            else prBadge = `<span class="status-badge badge-none">🔴 Fermée</span>`;

            if (primaryPr.ciStatus === 'SUCCESS') ciBadge = `<span class="status-badge badge-ci-pass">✅ Pass</span>`;
            else if (primaryPr.ciStatus === 'FAILURE') ciBadge = `<span class="status-badge badge-ci-fail">❌ Fail</span>`;
            else if (primaryPr.ciStatus === 'IN_PROGRESS') ciBadge = `<span class="status-badge badge-ci-running">⏳ En cours</span>`;
          }
        }

        const tagsHtml = (c.labels || []).slice(0, 3).map(l => `<span class="mini-tag">${escapeXml(l)}</span>`).join(' ');

        html += `
          <tr onclick="openInspector('${c.id}')" style="cursor: pointer;">
            <td>${issueCol}</td>
            <td style="font-weight: 600;">${escapeXml(c.title)}</td>
            <td>${tagsHtml}</td>
            <td>${issueBadge}</td>
            <td>${prCol}</td>
            <td>${prBadge}</td>
            <td>${ciBadge}</td>
            <td style="font-size: 11px; color: var(--text-dim);">${c.updatedAt ? escapeXml(c.updatedAt.substring(0, 10)) : '—'}</td>
          </tr>
        `;
      });

      tbody.innerHTML = html;
    }

    // ============================================================
    // RENDER: PURE-SVG DAG GRAPH VIEW
    // ============================================================
    function setGraphPreset(preset) {
      graphPreset = preset;
      document.querySelectorAll('.graph-preset-group button').forEach(btn => btn.classList.remove('active'));
      const activeBtn = document.getElementById('btn-preset-' + preset);
      if (activeBtn) activeBtn.classList.add('active');

      if (preset === 'all') {
        activeTag = 'ALL';
      }
      renderTags();
      applyFilters();
    }

    function toggleCriticalPath() {
      criticalPathActive = !criticalPathActive;
      const btn = document.getElementById('btn-critical-path');
      btn.classList.toggle('active', criticalPathActive);
      renderGraph();
      if (criticalPathActive) {
        showToast('Chemin critique calculé dynamiquement sur le graphe actif !', '🎯');
      }
    }

    function getGraphCases() {
      const includeDeps = document.getElementById('graph-include-deps')?.checked ?? false;
      const filtered = getFilteredCases();
      let baseCases = [];

      // "design" keeps a curated issue list; everything else (version, all, tag)
      // follows the active filters — for "version" the version scope comes from
      // the #filter-version select via getFilteredCases().
      const designIds = [293, 294, 295, 296, 297, 298, 299, 300, 301, 302, 303, 304, 305, 306, 307, 308, 309, 310, 311, 312, 313, 314, 315, 316, 317, 318, 319, 320, 321, 330, 331, 332, 333, 335, 336, 337];

      if (graphPreset === 'design') {
        baseCases = filtered.filter(c => designIds.includes(c.effectiveNumber));
      } else {
        baseCases = filtered;
      }

      // If preset has 0 matches (e.g. searching a keyword), fallback to filtered cases
      if (baseCases.length === 0 && filtered.length > 0 && graphPreset !== 'tag') {
        baseCases = filtered;
      }

      if (!includeDeps || baseCases.length === 0) return baseCases;

      const caseMap = {};
      currentCases.forEach(c => { caseMap[c.effectiveNumber] = c; });
      const currentIds = new Set(baseCases.map(c => c.effectiveNumber));
      const toAdd = [];

      baseCases.forEach(c => {
        (c.deps || []).forEach(depNum => {
          if (!currentIds.has(depNum) && caseMap[depNum]) {
            toAdd.push(caseMap[depNum]);
            currentIds.add(depNum);
          }
        });
      });

      return baseCases.concat(toAdd);
    }

    function renderGraph() {
      const columnsLayer = document.getElementById('columns-layer');
      const edgesLayer = document.getElementById('edges-layer');
      const nodesLayer = document.getElementById('nodes-layer');
      columnsLayer.innerHTML = '';
      edgesLayer.innerHTML = '';
      nodesLayer.innerHTML = '';
      nodeCoords.clear();

      const activeCases = getGraphCases();
      if (activeCases.length === 0) {
        columnsLayer.innerHTML = `
          <text x="500" y="220" text-anchor="middle" fill="#64748b" font-size="16" font-weight="700">
            Aucune issue ne correspond aux filtres sélectionnés
          </text>
          <text x="500" y="250" text-anchor="middle" fill="#475569" font-size="13">
            Modifiez la recherche, le filtre d'état ou le tag pour afficher des chantiers
          </text>
        `;
        return;
      }

      const activeCaseMap = {};
      activeCases.forEach(c => { activeCaseMap[c.effectiveNumber] = c; });

      // 1. Dynamic Topological Layer calculation for active set
      const localLayers = {};
      function getLocalLayer(c, visited = new Set()) {
        if (localLayers[c.effectiveNumber] !== undefined) return localLayers[c.effectiveNumber];
        if (visited.has(c.effectiveNumber)) return 0;
        visited.add(c.effectiveNumber);

        const visibleDeps = (c.deps || []).filter(d => activeCaseMap[d]);
        let l = 0;
        if (visibleDeps.length > 0) {
          l = Math.max(...visibleDeps.map(d => getLocalLayer(activeCaseMap[d], visited))) + 1;
        }
        visited.delete(c.effectiveNumber);
        localLayers[c.effectiveNumber] = l;
        return l;
      }

      activeCases.forEach(c => getLocalLayer(c));

      // 2. Dynamic CPM (Critical Path Method) calculation
      const activeDependents = {};
      activeCases.forEach(c => { activeDependents[c.effectiveNumber] = []; });
      activeCases.forEach(c => {
        const v = c.effectiveNumber;
        (c.deps || []).forEach(u => {
          if (activeCaseMap[u]) {
            activeDependents[u].push(v);
          }
        });
      });

      const downstreamSpan = {};
      function getDownstreamSpan(num, visited = new Set()) {
        if (downstreamSpan[num] !== undefined) return downstreamSpan[num];
        if (visited.has(num)) return 0;
        visited.add(num);
        const children = activeDependents[num] || [];
        let s = 0;
        if (children.length > 0) {
          s = Math.max(...children.map(ch => getDownstreamSpan(ch, visited))) + 1;
        }
        visited.delete(num);
        downstreamSpan[num] = s;
        return s;
      }
      activeCases.forEach(c => getDownstreamSpan(c.effectiveNumber));

      let maxChainLen = 0;
      activeCases.forEach(c => {
        const num = c.effectiveNumber;
        const total = (localLayers[num] || 0) + (downstreamSpan[num] || 0) + 1;
        if (total > maxChainLen) maxChainLen = total;
      });

      const dynamicCriticalNodes = new Set();
      const dynamicCriticalEdges = new Set();

      if (maxChainLen > 1) {
        activeCases.forEach(c => {
          const num = c.effectiveNumber;
          const total = (localLayers[num] || 0) + (downstreamSpan[num] || 0) + 1;
          if (total === maxChainLen) {
            dynamicCriticalNodes.add(num);
          }
        });

        activeCases.forEach(c => {
          const v = c.effectiveNumber;
          if (dynamicCriticalNodes.has(v)) {
            (c.deps || []).forEach(u => {
              if (dynamicCriticalNodes.has(u) && localLayers[v] === (localLayers[u] + 1)) {
                dynamicCriticalEdges.add(u + '->' + v);
              }
            });
          }
        });
      }

      // Update button text and container class
      const critBtn = document.getElementById('btn-critical-path');
      if (critBtn) {
        if (maxChainLen > 1) {
          critBtn.innerHTML = criticalPathActive 
            ? `🎯 Chemin critique (${maxChainLen} étapes)` 
            : `🎯 Chemin critique (${maxChainLen} ét.)`;
          critBtn.disabled = false;
          critBtn.style.opacity = '1';
        } else {
          critBtn.innerHTML = '🎯 Chemin critique (aucun)';
          critBtn.disabled = true;
          critBtn.style.opacity = '0.5';
        }
      }

      const svgContainer = document.getElementById('graph-view-container');
      if (svgContainer) {
        svgContainer.classList.toggle('graph-critical-mode', criticalPathActive && maxChainLen > 1);
      }

      // 3. Group into layer columns
      const layersMap = new Map();
      activeCases.forEach(c => {
        const l = localLayers[c.effectiveNumber] || 0;
        if (!layersMap.has(l)) layersMap.set(l, []);
        layersMap.get(l).push(c);
      });
      currentLayersMap = layersMap;

      const layerKeys = Array.from(layersMap.keys()).sort((a,b) => a - b);
      let maxLayerLen = 0;
      layersMap.forEach(list => { if (list.length > maxLayerLen) maxLayerLen = list.length; });
      const totalHeight = Math.max(850, maxLayerLen * NODE_GAP_Y + 140);

      // Render layer column backgrounds & headers with copy button
      layerKeys.forEach(lIdx => {
        const colX = 60 + lIdx * LAYER_GAP_X;
        const colWidth = NODE_WIDTH + 40;
        const list = layersMap.get(lIdx) || [];
        
        const colRect = document.createElementNS('http://www.w3.org/2000/svg', 'rect');
        colRect.setAttribute('x', colX - 20);
        colRect.setAttribute('y', 20);
        colRect.setAttribute('width', colWidth);
        colRect.setAttribute('height', totalHeight);
        colRect.setAttribute('class', 'layer-header-rect');
        colRect.setAttribute('rx', '12');
        columnsLayer.appendChild(colRect);

        const colText = document.createElementNS('http://www.w3.org/2000/svg', 'text');
        colText.setAttribute('x', colX + NODE_WIDTH / 2);
        colText.setAttribute('y', 42);
        colText.setAttribute('text-anchor', 'middle');
        colText.setAttribute('class', 'layer-header-text');
        colText.textContent = `NIVEAU ${lIdx} (${list.length})`;
        columnsLayer.appendChild(colText);

        // Copy button in column header
        const copyG = document.createElementNS('http://www.w3.org/2000/svg', 'g');
        copyG.setAttribute('class', 'col-copy-btn');
        copyG.setAttribute('transform', `translate(${colX + (NODE_WIDTH - 130) / 2}, 54)`);
        copyG.onclick = (e) => {
          e.stopPropagation();
          copyColumnIssues(lIdx);
        };

        const copyBg = document.createElementNS('http://www.w3.org/2000/svg', 'rect');
        copyBg.setAttribute('width', '130');
        copyBg.setAttribute('height', '24');
        copyBg.setAttribute('rx', '12');
        copyBg.setAttribute('class', 'col-copy-bg');
        copyG.appendChild(copyBg);

        const copyText = document.createElementNS('http://www.w3.org/2000/svg', 'text');
        copyText.setAttribute('x', '65');
        copyText.setAttribute('y', '16');
        copyText.setAttribute('text-anchor', 'middle');
        copyText.setAttribute('class', 'col-copy-text');
        copyText.textContent = `📋 Copier (${list.length})`;
        copyG.appendChild(copyText);

        columnsLayer.appendChild(copyG);
      });

      // Compute node coordinates
      layerKeys.forEach(lIdx => {
        const list = layersMap.get(lIdx);
        // sort by critical first, then issue number
        list.sort((a, b) => (dynamicCriticalNodes.has(b.effectiveNumber) ? 1 : 0) - (dynamicCriticalNodes.has(a.effectiveNumber) ? 1 : 0) || a.effectiveNumber - b.effectiveNumber);

        const layerHeight = list.length * NODE_GAP_Y;
        const startY = Math.max(95, (totalHeight - layerHeight) / 2 + 45);

        list.forEach((c, idx) => {
          const x = 60 + lIdx * LAYER_GAP_X;
          const y = startY + idx * NODE_GAP_Y;
          nodeCoords.set(c.effectiveNumber, { x, y, case: c });
        });
      });

      // 3. Draw Edges (Exact Cubic Bezier Curves between rightCenter of source & leftCenter of target)
      activeCases.forEach(c => {
        const targetCoord = nodeCoords.get(c.effectiveNumber);
        if (!targetCoord) return;

        (c.deps || []).forEach(depNum => {
          const sourceCoord = nodeCoords.get(depNum);
          if (!sourceCoord) return; // GUARANTEE: Never draw link into the void!

          const isCrit = criticalPathActive && dynamicCriticalEdges.has(depNum + '->' + c.effectiveNumber);

          const x1 = sourceCoord.x + NODE_WIDTH;
          const y1 = sourceCoord.y + NODE_HEIGHT / 2;
          const x2 = targetCoord.x;
          const y2 = targetCoord.y + NODE_HEIGHT / 2;
          const cx1 = x1 + (x2 - x1) * 0.5;
          const cx2 = x2 - (x2 - x1) * 0.5;

          const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
          path.setAttribute('d', `M ${x1} ${y1} C ${cx1} ${y1}, ${cx2} ${y2}, ${x2} ${y2}`);
          path.setAttribute('class', `edge-path edge-from-${depNum} edge-to-${c.effectiveNumber} ${isCrit ? 'critical-edge' : ''}`);
          path.setAttribute('marker-end', isCrit ? 'url(#arrow-critical)' : 'url(#arrow)');
          edgesLayer.appendChild(path);
        });
      });

      // 4. Draw SVG Nodes
      activeCases.forEach(c => {
        const coord = nodeCoords.get(c.effectiveNumber);
        if (!coord) return;

        const isStandalone = c.type === 'standalone_pr';
        const isClosed = c.state === 'CLOSED' || (isStandalone && c.primaryPr && (c.primaryPr.state === 'MERGED' || c.primaryPr.state === 'CLOSED'));
        const primaryPr = c.primaryPr;

        const isCritNode = dynamicCriticalNodes.has(c.effectiveNumber);

        const g = document.createElementNS('http://www.w3.org/2000/svg', 'g');
        g.setAttribute('class', `node-group node-${c.effectiveNumber} ${isCritNode ? 'critical-node' : ''}`);
        g.setAttribute('transform', `translate(${coord.x}, ${coord.y})`);
        g.setAttribute('onclick', `handleNodeClick(${c.effectiveNumber})`);

        let trackColor = '#38bdf8';
        if (c.track === 'Architecture') trackColor = '#6366f1';
        else if (c.track === 'Cache & Isar') trackColor = '#10b981';
        else if (c.track === 'Fiche Média') trackColor = '#f59e0b';
        else if (c.track === 'Listes & Biblio') trackColor = '#06b6d4';
        else if (c.track === 'Swipe') trackColor = '#ec4899';
        else if (c.track === 'Performance') trackColor = '#a855f7';
        else if (c.track === 'Réglages & Profil') trackColor = '#8b5cf6';
        else if (c.track === 'Validation & CI') trackColor = '#ef4444';

        // Title split for two SVG lines
        const cleanTitle = escapeXml(c.title || '');
        const words = cleanTitle.split(' ');
        let l1 = '';
        let l2 = '';
        words.forEach(w => {
          if ((l1 + ' ' + w).length <= 32 && !l2) {
            l1 += (l1 ? ' ' : '') + w;
          } else {
            l2 += (l2 ? ' ' : '') + w;
          }
        });
        if (l2.length > 35) l2 = l2.substring(0, 32) + '...';

        // Render SVG tags row with semantic theme classes
        let tagX = 12;
        let tagsSvg = '';
        const maxTagsX = NODE_WIDTH - 12;
        const labelsList = (c.labels || []).slice(0, 4);

        labelsList.forEach(lbl => {
          if (tagX > maxTagsX - 25) return;
          const displayLbl = lbl.length > 14 ? lbl.substring(0, 12) + '..' : lbl;
          const tagW = Math.min(maxTagsX - tagX, displayLbl.length * 6.2 + 12);

          let tagClass = 'tag-default';
          if (lbl.startsWith('v1.')) {
            tagClass = 'tag-v';
          } else if (lbl === 'bug') {
            tagClass = 'tag-bug';
          } else if (lbl === 'enhancement' || lbl === 'feature') {
            tagClass = 'tag-enhancement';
          } else if (lbl.startsWith('P1') || lbl.startsWith('P0')) {
            tagClass = 'tag-priority';
          } else if (lbl === 'PR Directe' || lbl === 'release') {
            tagClass = 'tag-release';
          }

          let tagIndex = selectableTags.indexOf(lbl);
          if (tagIndex < 0) tagIndex = 0;

          tagsSvg += `
            <g class="svg-node-tag ${tagClass}" onclick="event.stopPropagation(); selectTagAt(${tagIndex})">
              <rect class="svg-tag-bg" x="${tagX}" y="67" width="${tagW}" height="16" rx="4" ry="4" />
              <text class="svg-tag-text" x="${tagX + tagW / 2}" y="78.5" text-anchor="middle" font-size="9" font-weight="700">${escapeXml(displayLbl)}</text>
            </g>
          `;
          tagX += tagW + 5;
        });

        if (!tagsSvg) {
          tagsSvg = `<text class="node-no-tags" x="12" y="78.5" font-size="9.5" font-style="italic">Sans label</text>`;
        }

        // PR & CI footer content with theme classes
        const hideClosedPrs = document.getElementById('toggle-hide-closed-prs')?.checked || (document.getElementById('filter-issue-state')?.value === 'CLOSED');
        const shouldHidePr = isClosed && hideClosedPrs;
        let footerSvg = '';
        if (shouldHidePr) {
          footerSvg = `
            <text class="node-footer-none" x="12" y="103" font-size="10">🔒 Issue fermée</text>
            <text class="node-footer-none" x="${NODE_WIDTH - 12}" y="103" text-anchor="end" font-size="9.5">PR masquée</text>
          `;
        } else if (isStandalone && primaryPr) {
          let ciClass = 'ci-none';
          let ciText = '⚪ N/A';
          if (primaryPr.ciStatus === 'SUCCESS') { ciClass = 'ci-pass'; ciText = '✅ CI Pass'; }
          else if (primaryPr.ciStatus === 'FAILURE') { ciClass = 'ci-fail'; ciText = '❌ CI Fail'; }
          else if (primaryPr.ciStatus === 'IN_PROGRESS') { ciClass = 'ci-running'; ciText = '⏳ En cours'; }

          footerSvg = `
            <text class="node-footer-branch" x="12" y="103" font-size="10">🌿 ${escapeXml(primaryPr.branch ? (primaryPr.branch.length > 18 ? primaryPr.branch.substring(0, 16) + '..' : primaryPr.branch) : 'direct')}</text>
            <text class="node-footer-ci ${ciClass}" x="${NODE_WIDTH - 12}" y="103" text-anchor="end" font-weight="700" font-size="10.5">${ciText}</text>
          `;
        } else if (primaryPr) {
          const prClass = primaryPr.state === 'MERGED' ? 'pr-merged' : (primaryPr.state === 'OPEN' ? 'pr-open' : 'pr-closed');
          let ciClass = 'ci-none';
          let ciText = '⚪ N/A';
          if (primaryPr.ciStatus === 'SUCCESS') { ciClass = 'ci-pass'; ciText = '✅ CI Pass'; }
          else if (primaryPr.ciStatus === 'FAILURE') { ciClass = 'ci-fail'; ciText = '❌ CI Fail'; }
          else if (primaryPr.ciStatus === 'IN_PROGRESS') { ciClass = 'ci-running'; ciText = '⏳ En cours'; }

          footerSvg = `
            <text class="node-footer-pr ${prClass}" x="12" y="103" font-weight="700" font-size="10.5">PR #${primaryPr.number} (${escapeXml(primaryPr.state)})</text>
            <text class="node-footer-ci ${ciClass}" x="${NODE_WIDTH - 12}" y="103" text-anchor="end" font-weight="700" font-size="10.5">${ciText}</text>
          `;
        } else {
          footerSvg = `
            <text class="node-footer-none" x="12" y="103" font-size="10">⚪ Pas de PR</text>
            <text class="node-footer-suggested" x="${NODE_WIDTH - 12}" y="103" text-anchor="end" font-family="monospace" font-size="9.5">${escapeXml(c.suggestedBranch.substring(0, 20))}...</text>
          `;
        }

        g.innerHTML = `
          <rect class="node-bg" width="${NODE_WIDTH}" height="${NODE_HEIGHT}" rx="10" ry="10" />
          <rect class="node-header-bg" x="0" y="0" width="${NODE_WIDTH}" height="26" rx="10" ry="10" />
          <rect class="node-header-bg" x="0" y="18" width="${NODE_WIDTH}" height="8" />
          <line class="node-header-line" x1="0" y1="26" x2="${NODE_WIDTH}" y2="26" stroke-width="1" />
          <circle cx="14" cy="13" r="4" fill="${trackColor}" />
          <text class="node-id-text ${isStandalone ? 'id-pr' : 'id-issue'}" x="24" y="17" font-weight="700" font-size="11" font-family="monospace">${isStandalone ? 'PR #' + c.prNumber : 'Issue #' + c.issueNumber}</text>
          <text class="node-state-text ${isStandalone ? (primaryPr && primaryPr.state === 'MERGED' ? 'state-closed' : 'state-open') : (isClosed ? 'state-closed' : 'state-open')}" x="${NODE_WIDTH - 12}" y="17" text-anchor="end" font-size="9.5" font-weight="700">
            ${isStandalone ? (primaryPr && primaryPr.state === 'MERGED' ? '🟣 FUSIONNÉE' : '🟢 OUVERTE') : (isClosed ? '🟣 FERMÉE' : '🟢 OUVERTE')}
          </text>
          <text class="node-title-l1" x="12" y="42" font-size="11" font-weight="700">${l1}</text>
          <text class="node-title-l2" x="12" y="55" font-size="10.5" font-weight="500">${l2}</text>
          ${tagsSvg}
          <line class="node-divider-line" x1="8" y1="89" x2="${NODE_WIDTH - 8}" y2="89" stroke-width="1" />
          ${footerSvg}
        `;

        nodesLayer.appendChild(g);
      });

      updateGraphTransform();
    }

    
    function copyColumnIssues(lIdx) {
      if (!currentLayersMap || !currentLayersMap.has(lIdx)) {
        showToast('Aucune issue trouvée dans cette colonne', '⚠️');
        return;
      }
      const list = currentLayersMap.get(lIdx) || [];
      if (list.length === 0) {
        showToast('Aucune issue trouvée dans cette colonne', '⚠️');
        return;
      }

      const lines = list.map(c => {
        if (c.issue) {
          return '#' + c.issue.number + ' - ' + c.issue.title;
        } else if (c.pr) {
          return 'PR #' + c.pr.number + ' - ' + c.pr.title;
        }
        return '#' + c.effectiveNumber + ' - ' + (c.title || '');
      });

      const text = lines.join(String.fromCharCode(10));

      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(() => {
          showToast(`${list.length} chantiers du Niveau ${lIdx} copiés !`, '📋');
        }).catch(() => {
          fallbackCopyText(text, list.length, lIdx);
        });
      } else {
        fallbackCopyText(text, list.length, lIdx);
      }
    }

    function fallbackCopyText(text, count, lIdx) {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.left = '-9999px';
      document.body.appendChild(ta);
      ta.select();
      try {
        document.execCommand('copy');
        showToast(`${count} chantiers du Niveau ${lIdx} copiés !`, '📋');
      } catch (e) {
        showToast('Erreur lors de la copie', '⚠️');
      }
      document.body.removeChild(ta);
    }

    function handleNodeClick(issueNum) {
      if (selectedIssueNumber === issueNum) {
        clearSelection();
        return;
      }
      selectedIssueNumber = issueNum;

      // Find all upstream ancestors and downstream children
      const ancestors = new Set();
      const descendants = new Set();

      function getAncestors(num) {
        const node = nodeCoords.get(num);
        if (!node) return;
        (node.case.deps || []).forEach(d => {
          if (!ancestors.has(d)) {
            ancestors.add(d);
            getAncestors(d);
          }
        });
      }

      function getDescendants(num) {
        const node = nodeCoords.get(num);
        if (!node) return;
        (node.case.dependents || []).forEach(d => {
          if (!descendants.has(d)) {
            descendants.add(d);
            getDescendants(d);
          }
        });
      }

      getAncestors(issueNum);
      getDescendants(issueNum);

      // Highlight/dim nodes
      document.querySelectorAll('.node-group').forEach(el => {
        el.classList.remove('selected', 'highlight-dep', 'highlight-child', 'dimmed');
      });

      nodeCoords.forEach((coord, num) => {
        const el = document.querySelector(`.node-${num}`);
        if (!el) return;
        if (num === issueNum) el.classList.add('selected');
        else if (ancestors.has(num)) el.classList.add('highlight-dep');
        else if (descendants.has(num)) el.classList.add('highlight-child');
        else el.classList.add('dimmed');
      });

      // Highlight/dim edges
      document.querySelectorAll('.edge-path').forEach(edge => {
        edge.classList.remove('highlight-dep', 'highlight-child', 'dimmed');
        const fromClass = Array.from(edge.classList).find(c => c.startsWith('edge-from-'));
        const toClass = Array.from(edge.classList).find(c => c.startsWith('edge-to-'));
        if (!fromClass || !toClass) return;

        const fromNum = parseInt(fromClass.replace('edge-from-', ''));
        const toNum = parseInt(toClass.replace('edge-to-', ''));

        if (toNum === issueNum || ancestors.has(toNum) && ancestors.has(fromNum)) {
          edge.classList.add('highlight-dep');
          edge.setAttribute('marker-end', 'url(#arrow-highlight-dep)');
        } else if (fromNum === issueNum || descendants.has(fromNum) && descendants.has(toNum)) {
          edge.classList.add('highlight-child');
          edge.setAttribute('marker-end', 'url(#arrow-highlight-child)');
        } else {
          edge.classList.add('dimmed');
          edge.setAttribute('marker-end', 'url(#arrow)');
        }
      });

      const targetCase = currentCases.find(c => c.effectiveNumber === issueNum);
      if (targetCase) {
        openInspector(targetCase.id);
      } else {
        openInspector('issue-' + issueNum);
      }
    }

    function clearSelection() {
      closeInspector();
    }

    function updateGraphTransform() {
      const vp = document.getElementById('viewport-transform');
      if (vp) {
        vp.setAttribute('transform', `translate(${graphPanX}, ${graphPanY}) scale(${graphScale})`);
      }
    }

    function graphZoom(factor) {
      graphScale = Math.max(0.25, Math.min(2.5, graphScale * factor));
      updateGraphTransform();
    }

    function graphResetZoom() {
      graphScale = 0.95;
      graphPanX = 60;
      graphPanY = 80;
      updateGraphTransform();
    }

    function graphFit() {
      graphScale = 0.7;
      graphPanX = 40;
      graphPanY = 40;
      updateGraphTransform();
    }

    // SVG Drag & Pan
    const svgEl = document.getElementById('graph-svg');
    svgEl.addEventListener('mousedown', (e) => {
      if (e.target.closest('.node-group') || e.target.closest('button')) return;
      isDragging = true;
      dragStartX = e.clientX - graphPanX;
      dragStartY = e.clientY - graphPanY;
    });

    window.addEventListener('mousemove', (e) => {
      if (!isDragging) return;
      graphPanX = e.clientX - dragStartX;
      graphPanY = e.clientY - dragStartY;
      updateGraphTransform();
    });

    window.addEventListener('mouseup', () => {
      isDragging = false;
    });

    svgEl.addEventListener('wheel', (e) => {
      e.preventDefault();
      const zoomFactor = e.deltaY < 0 ? 1.08 : 0.92;
      graphZoom(zoomFactor);
    }, { passive: false });

    svgEl.addEventListener('click', (e) => {
      if (e.target.closest('.node-group') || e.target.closest('button') || e.target.closest('.graph-top-bar')) return;
      closeInspector();
    });

    window.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') {
        closeInspector();
        closeTokenModal();
      }
    });

    // ============================================================
    // VIEW SWITCHER
    // ============================================================
    function switchView(viewName) {
      currentView = viewName;
      try {
        localStorage.setItem('mediavore_tracking_view', viewName);
      } catch (e) {}
      document.getElementById('btn-view-cards').classList.toggle('active', viewName === 'cards');
      document.getElementById('btn-view-graph').classList.toggle('active', viewName === 'graph');
      document.getElementById('btn-view-table').classList.toggle('active', viewName === 'table');

      document.getElementById('cases-grid-container').style.display = viewName === 'cards' ? 'grid' : 'none';
      document.getElementById('graph-view-container').style.display = viewName === 'graph' ? 'block' : 'none';
      document.getElementById('table-view-container').style.display = viewName === 'table' ? 'block' : 'none';

      applyFilters();
    }

    // ============================================================
    // SIDE INSPECTOR DRAWER
    // ============================================================
    function openInspector(caseId) {
      const c = currentCases.find(item => item.id === caseId || (item.issueNumber && ('issue-' + item.issueNumber) === caseId) || (item.prNumber && ('pr-' + item.prNumber) === caseId));
      if (!c) return;

      const isStandalone = c.type === 'standalone_pr';
      selectedIssueNumber = c.effectiveNumber;

      // Highlight selected card in cards grid
      document.querySelectorAll('.case-card').forEach(card => card.classList.remove('selected'));
      const cardEl = document.getElementById('card-' + c.id);
      if (cardEl) cardEl.classList.add('selected');

      // Highlight selected row in table view
      document.querySelectorAll('#table-body tr').forEach(row => row.classList.remove('selected-row'));

      const drawer = document.getElementById('inspector-drawer');
      if (isStandalone) {
        const prState = c.primaryPr ? c.primaryPr.state : 'MERGED';
        const stBadge = prState === 'MERGED' 
          ? '<span class="status-badge badge-merged">Fusionnée</span>' 
          : (prState === 'OPEN' ? '<span class="status-badge badge-open">Ouverte</span>' : '<span class="status-badge badge-none">Fermée</span>');

        document.getElementById('drawer-title').innerHTML = `
          <span style="color: var(--accent-purple);">🔀 PR Directe #${c.prNumber}</span>
          ${stBadge}
        `;
      } else {
        document.getElementById('drawer-title').innerHTML = `
          <span style="color: var(--accent-cyan);">Issue #${c.issueNumber}</span>
          ${c.state === 'CLOSED' ? '<span class="status-badge badge-closed">Fermée</span>' : '<span class="status-badge badge-open">Ouverte</span>'}
        `;
      }

      let prDetailsHtml = '';
      if (c.hasPr && c.prs) {
        prDetailsHtml = c.prs.map(p => {
          const checksList = (p.checks || []).map(chk => `
            <div style="display: flex; justify-content: space-between; padding: 4px 0; border-bottom: 1px solid var(--border-subtle); font-size: 11.5px;">
              <span>${escapeXml(chk.name)}</span>
              <span style="font-weight: 700; color: ${chk.conclusion === 'SUCCESS' ? 'var(--accent-green)' : 'var(--accent-rose)'};">
                ${chk.conclusion === 'SUCCESS' ? '✓ Succès' : (escapeXml(chk.conclusion) || 'En attente')}
              </span>
            </div>
          `).join('');

          return `
            <div style="background: var(--bg-dark); border: 1px solid var(--border-card); border-radius: var(--radius-sm); padding: 12px; margin-bottom: 10px;">
              <div style="display: flex; justify-content: space-between; margin-bottom: 6px;">
                <span style="font-weight: 700; color: var(--accent-purple);">
                  <a href="${escapeXml(safeUrl(p.url))}" target="_blank" style="color: inherit;">Pull Request #${p.number} ↗</a>
                </span>
                <span class="status-badge ${p.state === 'MERGED' ? 'badge-merged' : 'badge-open'}">${escapeXml(p.state)}</span>
              </div>
              <div style="font-size: 11px; font-family: monospace; color: var(--accent-cyan); margin-bottom: 8px;">
                🌿 ${escapeXml(p.branch)}
              </div>
              <div style="font-size: 11px; color: var(--text-dim); margin-bottom: 10px;">
                ${p.mergedAt ? 'Fusionnée le ' + escapeXml(p.mergedAt.substring(0, 10)) : 'Créée le ' + (p.createdAt ? escapeXml(p.createdAt.substring(0, 10)) : '—')}
              </div>
              <div style="font-size: 11px; text-transform: uppercase; font-weight: 700; color: var(--text-dim); margin-bottom: 4px;">
                Vérifications CI (${(p.checks || []).length})
              </div>
              <div style="margin-top: 4px;">
                ${checksList || '<span style="font-size: 11px; color: var(--text-dim);">Aucun check enregistré</span>'}
              </div>
            </div>
          `;
        }).join('');
      } else {
        prDetailsHtml = `
          <div style="font-size: 12px; color: var(--text-dim); margin-bottom: 10px;">
            Aucune PR liée pour cette issue.
          </div>
          <div style="font-size: 11px; text-transform: uppercase; font-weight: 700; color: var(--text-dim); margin-bottom: 6px;">
            Branche de travail conseillée
          </div>
          <div class="drawer-code-block" style="margin-bottom: 10px;">
            git checkout -b ${escapeXml(c.suggestedBranch)}
          </div>
        `;
      }

      const labelsHtml = (c.labels || []).map(l => `<span class="mini-tag">${escapeXml(l)}</span>`).join(' ');

      if (isStandalone) {
        const p = c.primaryPr;
        const checksList = p && (p.checks || []).map(chk => `
          <div style="display: flex; justify-content: space-between; padding: 4px 0; border-bottom: 1px solid var(--border-subtle); font-size: 11.5px;">
            <span>${escapeXml(chk.name)}</span>
            <span style="font-weight: 700; color: ${chk.conclusion === 'SUCCESS' ? 'var(--accent-green)' : 'var(--accent-rose)'};">
              ${chk.conclusion === 'SUCCESS' ? '✓ Succès' : (escapeXml(chk.conclusion) || 'En attente')}
            </span>
          </div>
        `).join('');

        document.getElementById('drawer-body').innerHTML = `
          <div class="drawer-section">
            <div class="drawer-section-title">🔀 PR Directe (Sans Issue Déclarée)</div>
            <div style="font-size: 14px; font-weight: 700; line-height: 1.4; margin-bottom: 8px;">${escapeXml(c.title)}</div>
            <div style="margin-bottom: 12px;">${labelsHtml}</div>
            <div style="font-size: 11px; font-family: monospace; color: var(--accent-cyan); margin-bottom: 8px;">
              🌿 Branche : ${escapeXml(p ? p.branch : 'main')}
            </div>
            <div style="font-size: 11px; color: var(--text-dim); margin-bottom: 12px;">
              ${p && p.mergedAt ? 'Fusionnée le ' + escapeXml(p.mergedAt.substring(0, 10)) : 'Créée le ' + (c.createdAt ? escapeXml(c.createdAt.substring(0, 10)) : '—')}
            </div>
            <a href="${escapeXml(safeUrl(c.url))}" target="_blank" class="btn btn-primary" style="width: 100%; justify-content: center;">
              Voir la Pull Request sur GitHub ↗
            </a>
          </div>

          <div class="drawer-section">
            <div class="drawer-section-title">⚡ Vérifications & Statut CI (${p && (p.checks || []).length})</div>
            <div style="background: var(--bg-dark); border: 1px solid var(--border-card); border-radius: var(--radius-sm); padding: 12px;">
              ${checksList || '<span style="font-size: 11px; color: var(--text-dim);">Aucun check détaillé enregistré</span>'}
            </div>
          </div>

          <div class="drawer-section">
            <div class="drawer-section-title">📝 Contenu de la PR</div>
            <div class="md-body">
              ${renderBody(c.body)}
            </div>
          </div>
        `;
      } else {
        // Dependency relations chips in drawer
        const depsChips = (c.deps || []).map(d => `<span class="mini-tag" style="cursor: pointer;" onclick="handleNodeClick(${d})">#${d}</span>`).join(' ') || '<span style="color: var(--text-dim); font-size: 11px;">Aucune (Niveau 0)</span>';
        const childChips = (c.dependents || []).map(d => `<span class="mini-tag" style="cursor: pointer;" onclick="handleNodeClick(${d})">#${d}</span>`).join(' ') || '<span style="color: var(--text-dim); font-size: 11px;">Aucun</span>';

        document.getElementById('drawer-body').innerHTML = `
          <div class="drawer-section">
            <div class="drawer-section-title">📌 Informations de l'Issue</div>
            <div style="font-size: 14px; font-weight: 700; line-height: 1.4; margin-bottom: 8px;">${escapeXml(c.title)}</div>
            <div style="margin-bottom: 12px;">${labelsHtml}</div>
            <div style="display: flex; gap: 8px; margin-bottom: 12px;">
              <div style="flex: 1; font-size: 11px;">
                <span style="color: var(--text-dim);">Dépend de :</span><br>
                <div style="margin-top: 4px;">${depsChips}</div>
              </div>
              <div style="flex: 1; font-size: 11px;">
                <span style="color: var(--text-dim);">Débloque :</span><br>
                <div style="margin-top: 4px;">${childChips}</div>
              </div>
            </div>
            <a href="${escapeXml(safeUrl(c.url))}" target="_blank" class="btn btn-primary" style="width: 100%; justify-content: center;">
              Voir l'Issue sur GitHub ↗
            </a>
          </div>

          <div class="drawer-section">
            <div class="drawer-section-title">🔀 Pull Request(s) & CI</div>
            ${prDetailsHtml}
          </div>

          <div class="drawer-section">
            <div class="drawer-section-title">📝 Description de l'Issue</div>
            <div class="md-body">
              ${renderBody(c.body)}
            </div>
          </div>
        `;
      }

      drawer.classList.add('open');
    }

    function closeInspector() {
      // 1. Hide inspector drawer
      const drawer = document.getElementById('inspector-drawer');
      if (drawer) drawer.classList.remove('open');

      // 2. Clear graph focus & un-dim all nodes and edges
      selectedIssueNumber = null;
      document.querySelectorAll('.node-group').forEach(el => {
        el.classList.remove('selected', 'highlight-dep', 'highlight-child', 'dimmed');
      });
      document.querySelectorAll('.edge-path').forEach(edge => {
        edge.classList.remove('highlight-dep', 'highlight-child', 'dimmed');
        const isCrit = criticalPathActive && edge.classList.contains('critical-edge');
        edge.setAttribute('marker-end', isCrit ? 'url(#arrow-critical)' : 'url(#arrow)');
      });

      // 3. Clear card selection in cards view
      document.querySelectorAll('.case-card').forEach(card => {
        card.classList.remove('selected');
      });

      // 4. Clear table row selection in table view
      document.querySelectorAll('#table-body tr').forEach(row => {
        row.classList.remove('selected-row');
      });
    }

    function clearSelection() {
      closeInspector();
    }

    // ============================================================
    // LIVE LOADING OF OPEN ISSUES (GitHub API live sync)
    // ============================================================
    // Lightweight: each cycle only fetches OPEN issues/PRs
    // (issues?state=open + pulls?state=open), merged into the cache.
    // Everything else (CI, reviews, closed items, frozen statuses) is incremental.

    function countApiRequest() {
      apiCallCount++;
    }

    // GET on api.github.com with the headers (optional token); 404 -> null.
    async function gitHubFetch(url) {
      countApiRequest();
      const res = await fetch(url, { headers: gitHubHeaders() });
      if (res.status === 404) return null;
      if (!res.ok) {
        if (res.status === 403 || res.status === 429) {
          throw new Error('Limite API GitHub atteinte. Renseignez un token dans "🔑 Token" pour continuer.');
        }
        throw new Error(`Erreur API GitHub ${res.status} (${url}) : synchronisation incomplète.`);
      }
      return res.json();
    }

    // Pagination: the API returns the most recent items first; any page not loaded
    // leaves the older issues frozen in their cached state.
    async function fetchGitHubPages(baseUrl, maxPages = 50) {
      const all = [];
      for (let page = 1; page <= maxPages; page++) {
        const res = await fetch(`${baseUrl}&per_page=100&page=${page}`, {
          headers: gitHubHeaders(),
        });
        countApiRequest();
        if (!res.ok) {
          if (res.status === 403 || res.status === 429) {
            throw new Error('Limite API GitHub atteinte. Renseignez un token dans "🔑 Token" pour continuer.');
          }
          throw new Error(`Erreur API GitHub ${res.status} (page ${page}) : synchronisation incomplète.`);
        }
        const batch = await res.json();
        if (!Array.isArray(batch) || batch.length === 0) return { items: all, truncated: false };
        all.push(...batch);
        if (batch.length < 100) return { items: all, truncated: false };
      }
      return { items: all, truncated: true };
    }

    function gitHubHeaders() {
      const token = localStorage.getItem('mediavore_github_token') || '';
      const headers = { 'Accept': 'application/vnd.github.v3+json' };
      if (token) headers['Authorization'] = 'token ' + token;
      return headers;
    }

    // CI status (check-runs on the head SHA) + reviews: only for open PRs whose head
    // changed (ciSha !== headSha) or whose CI is not finished, never for a PR that is
    // already complete and unchanged.
    function prNeedsCiRefresh(pr) {
      if (pr.state !== 'OPEN') return false;
      return pr.ciSha !== pr.headSha || pr.ciStatus === 'IN_PROGRESS';
    }

    async function fetchCi(pr) {
      const res = await fetch(`https://api.github.com/repos/Zimberts/MediaVore/commits/${pr.headSha}/check-runs?per_page=100`, { headers: gitHubHeaders() });
      countApiRequest();
      if (!res.ok) {
        if (res.status === 403 || res.status === 429) throw new Error('RATE_LIMIT');
        return; // 404 (deleted commit, fork): keep the previous value
      }
      const data = await res.json();
      const runs = Array.isArray(data.check_runs) ? data.check_runs : [];
      // A check can be re-run: keep the most recent run per name.
      const checks = TrackingSyncCore.latestChecks(runs);
      pr.checks = checks;
      pr.ciStatus = TrackingSyncCore.computeCiStatus(checks);
      pr.ciSha = pr.headSha;
    }

    // ---- Reviews (open PRs): last APPROVED / CHANGES_REQUESTED / DISMISSED decision of each reviewer ----
    async function fetchReviews(pr) {
      const res = await fetch(`https://api.github.com/repos/Zimberts/MediaVore/pulls/${pr.number}/reviews?per_page=100`, { headers: gitHubHeaders() });
      countApiRequest();
      if (!res.ok) {
        if (res.status === 403 || res.status === 429) throw new Error('RATE_LIMIT');
        return;
      }
      const reviews = await res.json();
      const { approvedBy, reviewDecision } = TrackingSyncCore.aggregateReviews(Array.isArray(reviews) ? reviews : []);
      pr.approvedBy = approvedBy;
      pr.reviewDecision = reviewDecision;
    }

    // Refresh CI + reviews in batches of 8 parallel requests.
    async function refreshCiBatch(ciTodo) {
      let ciRateLimited = false;
      for (let i = 0; i < ciTodo.length && !ciRateLimited; i += 8) {
        const slice = ciTodo.slice(i, i + 8);
        const results = await Promise.allSettled([
          ...slice.map(fetchCi),
          ...slice.filter(pr => pr.state === 'OPEN').map(fetchReviews)
        ]);
        if (results.some(r => r.status === 'rejected')) ciRateLimited = true;
      }
      return ciRateLimited;
    }

    async function autoSyncGitHub(silent = false) {
      const dot = document.getElementById('sync-dot');
      const label = document.getElementById('sync-label');
      const bar = document.getElementById('update-progress-bar');
      const icon = document.getElementById('refresh-icon');

      if (!silent) {
        dot.classList.add('syncing');
        label.innerText = 'Sync en cours...';
        bar.style.width = '15%';
        if (icon) icon.style.animation = 'pulse 0.8s infinite';
      }

      apiCallCount = 0;

      try {
        bar.style.width = '25%';
        // 1. Refresh ONLY the open items (issues + pulls).
        const [openItems, openPulls] = await Promise.all([
          fetchGitHubPages('https://api.github.com/repos/Zimberts/MediaVore/issues?state=open'),
          fetchGitHubPages('https://api.github.com/repos/Zimberts/MediaVore/pulls?state=open'),
        ]);
        bar.style.width = '55%';

        // 2. Pure merge (see sync-core.js) with the open lists.
        TrackingSyncCore.mergeGitHubData(currentCases, openItems.items, openPulls.items);

        // 3. Items open in the cache but missing from the open lists must be
        //    re-checked one by one (otherwise they would stay "open" forever).
        //    This covers whole cases (issues + standalone PRs) AND the linked
        //    PRs inside issue cases: a PR that merges or closes while its issue
        //    stays open leaves `pulls?state=open` without making the case stale.
        const presentNumberSet = new Set();
        openItems.items.forEach(i => presentNumberSet.add(i.number));
        const presentPullNumberSet = new Set();
        openPulls.items.forEach(p => presentPullNumberSet.add(p.number));
        const staleCases = TrackingSyncCore.staleOpenCaseNumbers(currentCases, presentNumberSet);
        const stalePrs = TrackingSyncCore.staleOpenPrNumbers(currentCases, presentPullNumberSet);
        pendingStaleCount = 0;
        const MAX_STALE_FETCH = 10;
        const staleTotal = staleCases.length + stalePrs.length;
        if (staleTotal > 0 && staleTotal <= MAX_STALE_FETCH) {
          const seen = new Set();
          // Whole stale cases: `/issues/<n>` (plus `/pulls/<n>` when it is a PR).
          for (const num of staleCases) {
            if (seen.has(num)) continue;
            seen.add(num);
            const isPrCase = currentCases.some(c =>
              c.type === 'standalone_pr' &&
              (c.prNumber === num || c.effectiveNumber === num));
            const item = await gitHubFetch(`https://api.github.com/repos/Zimberts/MediaVore/issues/${num}`);
            if (!item) continue; // 404: keep the cached value
            let pull = null;
            if (item.pull_request || isPrCase) {
              pull = await gitHubFetch(`https://api.github.com/repos/Zimberts/MediaVore/pulls/${num}`);
            }
            TrackingSyncCore.mergeGitHubData(currentCases, [item], pull ? [pull] : []);
          }
          // Stale linked PRs: `/pulls/<n>` only, merged by number.
          for (const num of stalePrs) {
            if (seen.has(num)) continue;
            seen.add(num);
            const pull = await gitHubFetch(`https://api.github.com/repos/Zimberts/MediaVore/pulls/${num}`);
            if (!pull) continue; // 404: keep the cached value
            TrackingSyncCore.mergeGitHubData(currentCases, [], [pull]);
          }
        } else if (staleTotal > MAX_STALE_FETCH) {
          pendingStaleCount = staleTotal;
          if (!silent) {
            showToast(`${staleTotal} case(s) restent à vérifier : utilisez « Charger l'historique ».`, '⏳');
          }
          console.info(`[tracking] ${staleTotal} open cases/PRs missing from the open lists: flagged for the next history load.`);
        }
        refreshHistoryButtonHint();
        bar.style.width = '75%';

        // 4. CI + reviews: only for the open PRs that need it (headSha changed
        //    or CI not finished). Complete, unchanged PRs are not fetched again.
        const allPrObjs = [];
        currentCases.forEach(c => (c.prs || []).forEach(pr => { if (pr.headSha && !allPrObjs.includes(pr)) allPrObjs.push(pr); }));
        const ciTodo = allPrObjs.filter(prNeedsCiRefresh);
        let ciRateLimited = false;
        if (ciTodo.length > 0) {
          ciRateLimited = await refreshCiBatch(ciTodo);
          bar.style.width = '88%';
        }
        relinkDependents();
        currentCases.sort((a, b) => (b.effectiveNumber || 0) - (a.effectiveNumber || 0));

        persistCache();

        bar.style.width = '100%';
        setTimeout(() => { bar.style.width = '0%'; }, 400);

        dot.classList.remove('syncing');
        const now = new Date().toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });
        label.innerText = `Sync: ${now}`;
        label.title = `Dernière synchro ${now} — ${apiCallCount} requête(s) API`;
        console.info(`[tracking] Sync done: ${apiCallCount} API request(s).`);

        renderVersionSelect();
        renderTags();
        applyFilters();

        if (ciRateLimited) {
          showToast('Statut CI partiel : limite API GitHub atteinte (renseignez un token).', '⚠️');
        } else if (!silent) {
          showToast(`Synchronisation terminée (${currentCases.length} issues vérifiées, ${apiCallCount} requêtes)`, '✓');
        }

      } catch (err) {
        console.warn('Sync failed:', err);
        dot.classList.remove('syncing');
        label.innerText = 'Sync hors-ligne';
        label.title = '';
        bar.style.width = '0%';
        if (!silent) showToast(err.message || 'Échec de synchronisation', '⚠️');
      } finally {
        if (icon) icon.style.animation = 'none';
      }
    }

    function persistCache() {
      try {
        localStorage.setItem('mediavore_dashboard_cases_v2', JSON.stringify(currentCases));
      } catch (e) {}
    }

    function triggerManualSync() {
      autoSyncGitHub(false);
    }

    function toggleAutoRefresh(enabled) {
      if (autoRefreshTimer) {
        clearInterval(autoRefreshTimer);
        autoRefreshTimer = null;
      }
      if (enabled) {
        autoRefreshTimer = setInterval(() => autoSyncGitHub(true), 120000);
        showToast('Auto-synchronisation activée (toutes les 2 min)');
      } else {
        showToast('Auto-synchronisation désactivée');
      }
    }

    // ============================================================
    // ON-DEMAND HISTORY LOADING (closed issues/PRs)
    // ============================================================
    // `issues?state=closed` + `pulls?state=closed` once (then only the changes via
    // `since=`), plus the CI backfill of closed PRs, 10 per click.
    const HISTORY_MAX_PAGES = 5;
    const HISTORY_CI_BACKFILL_PER_CLICK = 10;

    function maybeLoadHistory() {
      const versionFilter = document.getElementById('filter-version')?.value;
      const issueState = document.getElementById('filter-issue-state')?.value;
      if ((versionFilter === 'ALL' || issueState === 'CLOSED') && !historyRunning) {
        loadHistory();
      }
    }

    // Report pending stale-open items on the history button: fresh open lists
    // are fetched first, so until the user loads the history, these counts are
    // the only signal that some cases/PRs still need verification.
    function refreshHistoryButtonHint() {
      const historyBtn = document.getElementById('btn-history');
      if (!historyBtn) return;
      if (pendingStaleCount > 0) {
        historyBtn.title = `${pendingStaleCount} case(s)/PR(s) ouverte(s) absente(s) des listes ouvertes — chargez l'historique pour les re-vérifier`;
        historyBtn.innerHTML = `📚 Charger l'historique <span class="badge-stale">${pendingStaleCount}</span>`;
      } else {
        historyBtn.title = "Charger l'historique des issues/PR fermées et le statut CI rétroactif (10 PRs par clic)";
        historyBtn.innerHTML = '📚 Charger l\'historique';
      }
    }

    async function loadHistory() {
      if (historyRunning) return;
      historyRunning = true;
      const historyBtn = document.getElementById('btn-history');
      if (historyBtn) {
        historyBtn.disabled = true;
        historyBtn.innerText = 'Chargement…';
      }
      try {
        apiCallCount = 0;
        // Timestamp of the last complete load (null = first load). It is recorded
        // BEFORE the requests start: an item closed or updated while they ran has
        // an updated_at after this timestamp, so the next `since=` load still
        // picks it up (no gap between two loads).
        const fetchedAt = new Date().toISOString();
        const closedSince = historySince;
        const issuesUrl = 'https://api.github.com/repos/Zimberts/MediaVore/issues?state=closed'
          + (closedSince ? '&since=' + encodeURIComponent(closedSince) : '');
        const [closedItems, closedPulls] = await Promise.all([
          fetchGitHubPages(issuesUrl, HISTORY_MAX_PAGES),
          fetchGitHubPages('https://api.github.com/repos/Zimberts/MediaVore/pulls?state=closed', HISTORY_MAX_PAGES),
        ]);

        TrackingSyncCore.mergeGitHubData(currentCases, closedItems.items, closedPulls.items);
        relinkDependents();
        currentCases.sort((a, b) => (b.effectiveNumber || 0) - (a.effectiveNumber || 0));
        persistCache();

        // `since` is only reliable when everything was received (short last page),
        // otherwise later loads would miss some older items.
        if (!closedItems.truncated) {
          historySince = fetchedAt;
          try {
            localStorage.setItem('mediavore_tracking_history_since', historySince);
          } catch (e) {}
        }
        pendingStaleCount = 0;

        // CI backfill: closed/merged PRs whose SHA was never checked, at most 10
        // per click (the result is frozen once ciSha === headSha).
        const allPrObjs = [];
        currentCases.forEach(c => (c.prs || []).forEach(pr => { if (pr.headSha && !allPrObjs.includes(pr)) allPrObjs.push(pr); }));
        const closedTodo = allPrObjs
          .filter(pr => pr.state !== 'OPEN' && pr.ciSha !== pr.headSha)
          .sort((a, b) => (b.number || 0) - (a.number || 0))
          .slice(0, HISTORY_CI_BACKFILL_PER_CLICK);
        if (closedTodo.length > 0) {
          await refreshCiBatch(closedTodo);
        }

        renderVersionSelect();
        renderTags();
        applyFilters();

        const nowLabel = new Date().toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });
        showToast(`Historique chargé (${apiCallCount} requêtes)`, '📚');
        console.info(`[tracking] History: ${apiCallCount} API request(s).`);
        const label = document.getElementById('sync-label');
        if (label) {
          label.innerText = `Historique: ${nowLabel}`;
          label.title = `Dernier chargement d'historique ${nowLabel} — ${apiCallCount} requête(s) API`;
        }
      } catch (err) {
        console.warn('loadHistory failed:', err);
        showToast(err.message || 'Échec du chargement de l\'historique', '⚠️');
      } finally {
        historyRunning = false;
        pendingStaleCount = 0;
        refreshHistoryButtonHint();
        const historyBtn = document.getElementById('btn-history');
        if (historyBtn) {
          historyBtn.disabled = false;
        }
      }
    }


    // ============================================================
    // TOKEN MODAL
    // ============================================================
    function openTokenModal() {
      const modal = document.getElementById('token-modal');
      const input = document.getElementById('input-token');
      input.value = localStorage.getItem('mediavore_github_token') || '';
      modal.classList.add('open');
    }

    function closeTokenModal() {
      document.getElementById('token-modal').classList.remove('open');
    }

    function saveToken() {
      const token = document.getElementById('input-token').value.trim();
      if (token) {
        localStorage.setItem('mediavore_github_token', token);
        showToast('Clé GitHub enregistrée !', '🔑');
      } else {
        localStorage.removeItem('mediavore_github_token');
        showToast('Clé GitHub supprimée', 'ℹ️');
      }
      closeTokenModal();
      autoSyncGitHub(false);
    }

    // ============================================================
    // UTILITIES
    // ============================================================
    function escapeXml(unsafe) {
      if (!unsafe) return '';
      return unsafe
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/"/g, '&quot;')
        .replace(/'/g, '&#039;');
    }

    // Only allow http(s) URLs to reach href attributes; anything else becomes a no-op link.
    // Issue/PR body (GitHub Markdown) → safe HTML; see markdown.js for the security model.
    function renderBody(body) {
      const html = TrackingMarkdown.renderMarkdown(body, {
        issueUrl: n => `https://github.com/Zimberts/MediaVore/issues/${n}`
      });
      return html || '<span class="md-empty">Pas de description fournie.</span>';
    }

    function safeUrl(url) {
      return typeof url === 'string' && /^https?:\/\//i.test(url) ? url : '#';
    }

    function copyToClipboard(text) {
      navigator.clipboard.writeText(text).then(() => {
        showToast('Branche copiée dans le presse-papier : ' + text, '📋');
      });
    }

    // ============================================================
    // INITIALIZATION
    // ============================================================
    window.addEventListener('DOMContentLoaded', () => {
      // Schema of the local cases cache: change it ONLY when the shape of the
      // stored data changes (new key or breaking shape change), never for a
      // content change. A new value invalidates the existing cache
      // (mediavore_dashboard_cases_v2).
      const CACHE_SCHEMA_VERSION = 'schema-2';
      try {
        const cachedVer = localStorage.getItem('mediavore_dashboard_cache_ver');
        if (cachedVer !== CACHE_SCHEMA_VERSION) {
          localStorage.removeItem('mediavore_dashboard_cases_v2');
          localStorage.setItem('mediavore_dashboard_cache_ver', CACHE_SCHEMA_VERSION);
        } else {
          const cached = localStorage.getItem('mediavore_dashboard_cases_v2');
          if (cached) {
            const parsed = JSON.parse(cached);
            if (Array.isArray(parsed) && parsed.length >= currentCases.length) {
              currentCases = parsed;
            }
          }
        }
      } catch(e) {}

      // History: timestamp of the last complete load (used as `since=` on the
      // closed issues endpoint).
      historySince = localStorage.getItem('mediavore_tracking_history_since') || null;

      // Initialize Theme
      const savedTheme = localStorage.getItem('mediavore_theme_pref') || 'system';
      applyTheme(savedTheme);

      if (window.matchMedia) {
        window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
          const pref = localStorage.getItem('mediavore_theme_pref') || 'system';
          if (pref === 'system') {
            applyTheme('system');
          }
        });
      }

      // Home view: graph of the current version, open issues with an open or
      // unmerged PR. The chosen view is persisted.
      relinkDependents();
      renderVersionSelect();
      document.getElementById('filter-issue-state').value = 'OPEN';
      document.getElementById('filter-pr-presence').value = 'NOT_MERGED';
      switchView(currentView);
      renderTags();
      applyFilters();

      setTimeout(() => {
        autoSyncGitHub(true);
      }, 800);
    });
