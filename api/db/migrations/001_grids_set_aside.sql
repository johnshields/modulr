ALTER TABLE grids RENAME TO grids_old;

DROP TRIGGER IF EXISTS trg_grids_updated_at;
