-- LifeOS Collections: allow the `member_of` relation ("is catalogued in").
-- Additive: existing rows and installed app versions are unaffected
-- (older versions read 'member_of' as a simple link).
-- The single home collection per entity (metadata->>'home' = 'true') is
-- enforced by the app for now, not by an index.

ALTER TABLE entity_relations
  DROP CONSTRAINT IF EXISTS entity_relations_relation_type_check;

ALTER TABLE entity_relations
  ADD CONSTRAINT entity_relations_relation_type_check
  CHECK (relation_type IN (
    'requires', 'influences', 'part_of', 'context_for',
    'funded_by', 'relates_to', 'member_of'
  ));
