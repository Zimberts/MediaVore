// sync-core.js — Pure core shared between the tracking dashboard (app.js) and the
// snapshot generator (site/scripts/fetch-snapshot.mjs).
//
// This is a classic browser script with NO DOM access. It only defines
//   globalThis.TrackingSyncCore = { mergeGitHubData }
// so it can be loaded both as a plain <script> in index.html and, because the
// package is "type": "module", through `await import(...)` from Node.

(function () {
  'use strict';

  // Turn the raw `issues` and `pulls` arrays returned by the GitHub API into
  // dashboard "cases", mutating `cases` in place exactly like the original
  // inline code in app.js. `fetchedItems` is the combined issues endpoint
  // (pull requests are skipped via `item.pull_request`) and `fetchedPulls` the
  // pulls endpoint. Returns { newIssuesCount, updatedCount }.
  function mergeGitHubData(cases, fetchedItems, fetchedPulls) {
    const issueMap = {};
    cases.forEach(c => { issueMap[c.issueNumber] = c; });

    let newIssuesCount = 0;
    let updatedCount = 0;

    fetchedItems.forEach(item => {
      if (item.pull_request) return;

      const num = item.number;
      const labels = (item.labels || []).map(l => l.name);
      const state = item.state ? item.state.toUpperCase() : 'OPEN';

      if (issueMap[num]) {
        const ex = issueMap[num];
        if (ex.state !== state || ex.title !== item.title) updatedCount++;
        ex.state = state;
        ex.title = item.title;
        ex.labels = labels;
        ex.milestone = item.milestone ? item.milestone.title : null;
        ex.updatedAt = item.updated_at;
        ex.closedAt = item.closed_at;
      } else {
        const titleSlug = (item.title || '').toLowerCase().replace(/[^a-z0-9]+/g, '-').slice(0, 35);
        const prefix = labels.includes('bug') ? 'fix' : 'feat';
        const bodyText = item.body || '';

        // Extract body dependencies
        const extractedDeps = [];
        const bodyLines = (item.body || '').split(String.fromCharCode(10));
        bodyLines.forEach(bline => {
          if (/(?:Bloqu[eé]e? par|D[eé]pend(?:ances?| de)?|Epic)\s*:/i.test(bline)) {
            const cleanLine = bline.replace(/^.*?(?:Bloqu[eé]e? par|D[eé]pend(?:ances?| de)?|Epic)\s*:/i, '');
            if (/^\s*(?:aucune|none|rien)/i.test(cleanLine)) return;
            const nums = cleanLine.matchAll(/#(\d+)/g);
            for (const nm of nums) {
              const depId = parseInt(nm[1]);
              if (depId !== num && !extractedDeps.includes(depId)) {
                extractedDeps.push(depId);
              }
            }
          }
        });

        // Milestone check
        if (item.milestone && (item.milestone.title.includes('v1.5') || item.milestone.title.includes('1.5'))) {
          if (!labels.includes('v1.5.0')) labels.push('v1.5.0');
        }

        // Track classification
        let track = 'Fonctionnalité';
        if ([454, 455, 457, 458].includes(num)) track = 'Médias Manuels';
        else if ([442, 443].includes(num)) track = 'Découvrir';
        else if ([291].includes(num)) track = 'Onboarding';
        else if ([390, 379, 329, 412, 441, 285].includes(num)) track = 'Swipe';
        else if ([396, 311, 312, 325, 296, 286, 283, 284].includes(num)) track = 'Listes & Biblio';
        else if ([392, 393, 415, 332, 337, 300, 206].includes(num)) track = 'Réglages & Profil';
        else if ([335, 336, 230, 246].includes(num)) track = 'Succès';
        else if ([323, 324, 326, 327, 328, 334, 298, 10].includes(num)) track = 'Livres';
        else if (labels.some(l => l.toLowerCase().includes('bug'))) track = 'Bugfix';

        const newCase = {
          id: 'issue-' + num,
          type: 'issue',
          issueNumber: num,
          prNumber: null,
          effectiveNumber: num,
          title: item.title,
          state: state,
          labels: labels,
          milestone: item.milestone ? item.milestone.title : null,
          url: item.html_url,
          createdAt: item.created_at,
          updatedAt: item.updated_at,
          closedAt: item.closed_at,
          body: bodyText,
          suggestedBranch: `${prefix}/${num}-${titleSlug}`,
          hasPr: false,
          prs: [],
          primaryPr: null,
          track: track,
          layer: 0,
          critical: false,
          deps: extractedDeps,
          dependents: []
        };
        cases.push(newCase);
        issueMap[num] = newCase;
        newIssuesCount++;
      }
    });

    // Pair fetched PRs
    fetchedPulls.forEach(p => {
      const branch = p.head ? p.head.ref : '';
      const title = p.title || '';
      const body = p.body || '';

      let linkedIssueId = null;
      const matchBranch = branch.match(/(?:feat|fix|refactor|perf|chore|build|ci|test|bump|docs)\/(\d+)-/) || branch.match(/(\d+)-/);
      if (matchBranch && issueMap[parseInt(matchBranch[1])]) {
        linkedIssueId = parseInt(matchBranch[1]);
      }
      if (!linkedIssueId) {
        const matchTitle = title.match(/\(#(\d+)\)/);
        if (matchTitle && issueMap[parseInt(matchTitle[1])]) linkedIssueId = parseInt(matchTitle[1]);
      }
      if (!linkedIssueId) {
        const matchBody = body.match(/(?:closes|fixes|resolves|issue)\s*[:#\s]+(\d+)/i);
        if (matchBody && issueMap[parseInt(matchBody[1])]) linkedIssueId = parseInt(matchBody[1]);
      }

      if (linkedIssueId && issueMap[linkedIssueId]) {
        const c = issueMap[linkedIssueId];
        c.hasPr = true;
        if (!c.prs) c.prs = [];

        let prObj = c.prs.find(existing => existing.number === p.number);
        const pState = p.merged_at ? 'MERGED' : (p.state ? p.state.toUpperCase() : 'OPEN');

        if (!prObj) {
          prObj = {
            number: p.number,
            title: p.title,
            state: pState,
            isDraft: Boolean(p.draft),
            branch: branch,
            url: p.html_url,
            mergedAt: p.merged_at,
            createdAt: p.created_at,
            headSha: p.head ? p.head.sha : null,
            ciStatus: 'NONE',
            checks: []
          };
          c.prs.push(prObj);
        } else {
          prObj.state = pState;
          prObj.isDraft = Boolean(p.draft);
          prObj.title = p.title;
          prObj.mergedAt = p.merged_at;
          const sha = p.head ? p.head.sha : null;
          if (sha && prObj.headSha !== sha) { prObj.headSha = sha; prObj.ciSha = null; }
        }
        c.primaryPr = c.prs[0];
      } else {
        // Standalone PR!
        let standaloneCase = cases.find(item => item.type === 'standalone_pr' && item.prNumber === p.number);
        const pState = p.merged_at ? 'MERGED' : (p.state ? p.state.toUpperCase() : 'OPEN');
        if (standaloneCase) {
          standaloneCase.title = p.title;
          standaloneCase.state = pState;
          if (standaloneCase.primaryPr) {
            const spr = standaloneCase.primaryPr;
            spr.state = pState;
            spr.isDraft = Boolean(p.draft);
            spr.mergedAt = p.merged_at;
            const sha = p.head ? p.head.sha : null;
            if (sha && spr.headSha !== sha) { spr.headSha = sha; spr.ciSha = null; }
          }
        } else {
          const prObj = {
            number: p.number,
            title: p.title,
            state: pState,
            isDraft: Boolean(p.draft),
            branch: branch,
            url: p.html_url,
            mergedAt: p.merged_at,
            createdAt: p.created_at,
            headSha: p.head ? p.head.sha : null,
            ciStatus: 'NONE',
            checks: []
          };
          const rawLabels = (p.labels || []).map(l => l.name);
          if (!rawLabels.includes('PR Directe')) rawLabels.push('PR Directe');
          const newPrCase = {
            id: 'pr-' + p.number,
            type: 'standalone_pr',
            issueNumber: null,
            prNumber: p.number,
            effectiveNumber: p.number,
            title: p.title,
            state: pState,
            labels: rawLabels,
            milestone: null,
            url: p.html_url,
            createdAt: p.created_at,
            updatedAt: p.updated_at || p.created_at,
            closedAt: p.merged_at,
            body: p.body || '',
            suggestedBranch: branch,
            hasPr: true,
            prs: [prObj],
            primaryPr: prObj,
            track: 'Maintenance',
            layer: 0,
            critical: false,
            deps: [],
            dependents: []
          };
          cases.push(newPrCase);
          cases.sort((a,b) => b.effectiveNumber - a.effectiveNumber);
        }
      }
    });

    return { newIssuesCount, updatedCount };
  }

  globalThis.TrackingSyncCore = { mergeGitHubData };
})();
