-- WP17 slice 2 (phase 2 plan P26, P31, P57): who manages a customer's software.
--
-- SoftwareManagedBy is MSP (default) or Customer. With Customer, the
-- customer's Admin role sets the values on Customer > Software; with MSP, a
-- PSU Administrator sets them on Administration > Software. Switching keeps
-- the values.
--
-- SsmsVersion is the SSMS version the customer requires; empty follows the
-- global version of SoftwareRequirement. The customer's own tool archives
-- are files below the tool archive folder (customers\<customer id>), not rows.

ALTER TABLE Customer ADD COLUMN SoftwareManagedBy TEXT NOT NULL DEFAULT 'MSP' CHECK (SoftwareManagedBy IN ('MSP', 'Customer'));
ALTER TABLE Customer ADD COLUMN SsmsVersion TEXT;
ALTER TABLE Customer ADD COLUMN SsmsVersionChangedAt TEXT;
ALTER TABLE Customer ADD COLUMN SsmsVersionChangedBy TEXT;
