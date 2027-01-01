INSERT INTO grids (uid, path, path_key, runs, original, pending, sent, moved, created_at, updated_at)
SELECT 'GRD_' || substr(h, 1, 8) || '-' || substr(h, 9, 4) || '-' || substr(h, 13, 4) || '-' || substr(h, 17, 4) || '-' || substr(h, 21),
       path, path_key, runs, original, pending, sent, moved, created_at, updated_at
FROM (SELECT hex(randomblob(16)) AS h, * FROM grids_old ORDER BY id);

DROP TABLE grids_old;
