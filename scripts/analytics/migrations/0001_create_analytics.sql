-- Website analytics. One row per page view or event in `hits`, one row per
-- reading-time report in `engagements`. Nothing here identifies a person: no IP
-- address, no user-agent string, no query string except campaign tags, and only
-- the referring host. `visitor` is a salted hash that is comparable within one
-- UTC day (see collect.ts).

CREATE TABLE hits (
  id INTEGER PRIMARY KEY,
  at TEXT NOT NULL,
  site TEXT NOT NULL,
  name TEXT NOT NULL,
  path TEXT NOT NULL,
  referrer TEXT,
  utm_source TEXT,
  utm_medium TEXT,
  utm_campaign TEXT,
  props TEXT,
  country TEXT,
  region TEXT,
  city TEXT,
  asn INTEGER,
  network TEXT,
  device TEXT,
  os TEXT,
  browser TEXT,
  visitor TEXT,
  bot_agent INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX hits_site_at ON hits (site, at);

CREATE TABLE engagements (
  id INTEGER PRIMARY KEY,
  at TEXT NOT NULL,
  site TEXT NOT NULL,
  path TEXT NOT NULL,
  visitor TEXT,
  scroll_depth INTEGER,
  engaged_ms INTEGER,
  bot_agent INTEGER NOT NULL DEFAULT 0
);

CREATE INDEX engagements_site_at ON engagements (site, at);

-- One random salt per UTC day. The collector deletes it once the day is over.
CREATE TABLE salts (
  day TEXT PRIMARY KEY,
  salt TEXT NOT NULL
);

-- Cloud, hosting and proxy networks. People browse from home, office and mobile
-- networks, so a hit from one of these is almost always automated. The views
-- below leave them out. Cloudflare's own AS13335 is not listed because WARP
-- users are people, and neither are corporate security gateways (Zscaler,
-- Netskope, Cisco) or home ISPs that residential proxies happen to use. Add
-- rows with plain SQL as new crawler networks show up:
--   INSERT INTO datacenter_networks (asn, name) VALUES (64500, 'Example Hosting');
CREATE TABLE datacenter_networks (
  asn INTEGER PRIMARY KEY,
  name TEXT NOT NULL
);

INSERT INTO datacenter_networks (asn, name) VALUES
  (16509, 'Amazon AWS'),
  (14618, 'Amazon AWS'),
  (8987, 'Amazon'),
  (15169, 'Google'),
  (396982, 'Google Cloud'),
  (19527, 'Google'),
  (8075, 'Microsoft'),
  (32934, 'Meta'),
  (24940, 'Hetzner'),
  (213230, 'Hetzner Cloud'),
  (16276, 'OVH'),
  (14061, 'DigitalOcean'),
  (63949, 'Akamai Linode'),
  (20473, 'Vultr'),
  (12876, 'Scaleway'),
  (51167, 'Contabo'),
  (197540, 'netcup'),
  (31898, 'Oracle Cloud'),
  (45102, 'Alibaba Cloud'),
  (37963, 'Alibaba Cloud'),
  (132203, 'Tencent Cloud'),
  (45090, 'Tencent Cloud'),
  (136907, 'Huawei Cloud'),
  (55990, 'Huawei Cloud'),
  (36352, 'ColoCrossing'),
  (8100, 'QuadraNet'),
  (7941, 'Internet Archive'),
  (64286, 'LogicWeb'),
  (49981, 'WorldStream'),
  (212238, 'Datacamp'),
  (203020, 'HostRoyale'),
  (207990, 'HostRoyale'),
  (62874, 'Web2Objects'),
  (209709, 'code200'),
  (36040, 'YouTube'),
  -- Wholesale carriers: proxy services rent their addresses, and the bots that
  -- use them do report reading time.
  (2914, 'NTT'),
  (3257, 'GTT'),
  (3491, 'PCCW Global');

-- Human views. A browser reports reading time when a visitor hides or leaves a
-- page, and bots that load a page and stop there never do. So a visitor counts
-- as a person only after such a report or after an event (a goal, an outbound
-- click, a download, a form). People whose browser never reports are lost too,
-- and the last minutes of a visit are not in yet. A minimum reading time is not
-- used: it drops real visitors who stay a few seconds.
CREATE VIEW human_hits AS
SELECT *
FROM hits
WHERE bot_agent = 0
  AND (asn IS NULL OR asn NOT IN (SELECT asn FROM datacenter_networks))
  AND visitor IN (
    SELECT visitor FROM engagements
    UNION
    SELECT visitor FROM hits WHERE name NOT IN ('pageview', '404')
  );

CREATE VIEW human_engagements AS
SELECT *
FROM engagements
WHERE bot_agent = 0
  AND visitor IN (SELECT visitor FROM human_hits);
