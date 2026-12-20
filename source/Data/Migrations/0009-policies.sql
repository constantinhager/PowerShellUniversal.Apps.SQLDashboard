-- WP11 (phase 2 plan P17, P34): the baseline and every profile hold their
-- policies next to their settings, as a JSON list of rules:
-- {"setting", "type" (Lock, Range, Required, Forbidden), "value" (Lock: the
-- value the profile sets), "min", "max" (Range), "values" (Forbidden), and an
-- optional "reason"}. One save writes settings and rules together, and a
-- Lock always names the value its own profile sets.

ALTER TABLE BaselineProfile ADD COLUMN Policies TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(Policies));
ALTER TABLE Profile ADD COLUMN Policies TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(Policies));
