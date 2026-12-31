-- The human views keep the same people as before, but look each visitor up by
-- index, so a query on a site and a period reads that period's rows and not the
-- whole table. D1 limits the rows read per day for the whole account, and the
-- uptime monitor (scripts/uptime) shares that limit. Filter on `site` as well as
-- on `at`: the indexes start with it.
DROP VIEW human_engagements;
DROP VIEW human_hits;

CREATE INDEX hits_visitor ON hits (visitor);
CREATE INDEX engagements_visitor ON engagements (visitor);
-- Lets the check below skip the page views of a crawler that made thousands.
CREATE INDEX hits_visitor_events ON hits (visitor) WHERE name NOT IN ('pageview', '404');

CREATE VIEW human_hits AS
SELECT *
FROM hits
WHERE bot_agent = 0
  AND (asn IS NULL OR asn NOT IN (SELECT asn FROM datacenter_networks))
  AND (
    EXISTS (SELECT 1 FROM engagements AS e WHERE e.visitor = hits.visitor)
    OR EXISTS (SELECT 1 FROM hits AS event WHERE event.visitor = hits.visitor AND event.name NOT IN ('pageview', '404'))
  );

-- An engagement is itself the activity that human_hits asks for.
CREATE VIEW human_engagements AS
SELECT *
FROM engagements
WHERE bot_agent = 0
  AND EXISTS (
    SELECT 1 FROM hits AS h
    WHERE h.visitor = engagements.visitor
      AND h.bot_agent = 0
      AND (h.asn IS NULL OR h.asn NOT IN (SELECT asn FROM datacenter_networks))
  );
