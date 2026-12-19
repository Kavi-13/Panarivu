# Goldfish: Hostile Design Critic, BRAINSTORM
1 BLOCKER gold-rate fetch has no named source; no free keyless licensed Indian API known; scraping brittle/ToS. Need: named source + terms, max 1 fetch/day, 5 s timeout, no retry loop, last-good cache with "as of", manual primary, goals compute without fetch, no identifiers, kill switch or accept manual-only. Never authoritative.
2 BLOCKER schema + backup: backup.dart strict "table missing" check (~108-137); schemaVersion shared with backups; new tables must land in migration, exportAll/importAll, MemoryRepository, Excel export together, or old backups fail / goals silently dropped. Round-trip test.
3 MAJOR compute: mindset already ~2,100 lines; advisors + goals must read one shared precomputed month aggregate, computed once per entry change. Ceiling e.g. Insights < 200 ms with 5 years of entries; generated-dataset test.
4 MAJOR spec SPOF: "strongest disagreement" undefined (tie-break, no-verdict state); status on assumed returns reads as a promise -> label "projection, not a promise", conservative editable return, golden tests per rule.
5 MAJOR notifications: cap 1 consolidated/day + 1 month-end prompt; in-app state authoritative.
6 MAJOR money facts that expire (GST 3%, making charges, TN 11%, repo/returns) -> editable dated assumptions with "as of".
7 NIT verify merged manifest INTERNET; update privacy copy when fetch ships.
