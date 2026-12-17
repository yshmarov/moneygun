---
title: 'Website analytics'
description: 'What the website measures and how to switch it off.'
# Published only after params.analytics.enabled is set and the collector is
# deployed (docs/analytics.md). Remove this line, then link the page from the footer.
draft: true
---

This website counts visits with its own small script. It sets no cookies and stores nothing in your browser to recognise you.

Each visit stores the page, the site you came from, campaign tags in the address, your country, region and city as Cloudflare reports them, the network operator, your device type, operating system and browser, and how long and how far you read. It does not store your IP address or your browser's user-agent string. A different, random code is used each day to tell visitors apart within that day, and it is deleted afterwards. Statistics are deleted after two years.

If your browser sends Do Not Track or Global Privacy Control, nothing is counted. You can also exclude your visits yourself:

{{< analytics-optout >}}
