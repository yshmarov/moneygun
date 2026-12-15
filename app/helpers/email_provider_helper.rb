# frozen_string_literal: true

module EmailProviderHelper
  def email_provider(email)
    local, _, domain = email.to_s.strip.downcase.partition("@")
    return if local.blank?

    case domain
    when "gmail.com", "googlemail.com"
      { name: "Gmail", url: "https://mail.google.com/" }
    when "outlook.com", "hotmail.com", "live.com", "msn.com"
      { name: "Outlook", url: "https://outlook.live.com/mail/" }
    when "icloud.com", "me.com", "mac.com"
      { name: "iCloud Mail", url: "https://www.icloud.com/mail/" }
    when "yahoo.com", "myyahoo.com", "yahoo.co.uk", "yahoo.fr"
      { name: "Yahoo Mail", url: "https://mail.yahoo.com/" }
    when "proton.me", "protonmail.com", "protonmail.ch", "pm.me"
      { name: "Proton Mail", url: "https://mail.proton.me/" }
    when "gmx.de", "gmx.net", "mein.gmx"
      { name: "GMX", url: "https://www.gmx.net/" }
    when "web.de"
      { name: "WEB.DE", url: "https://web.de/" }
    when "t-online.de", "magenta.de"
      { name: "Telekom Mail", url: "https://email.t-online.de/" }
    when "orange.fr", "wanadoo.fr"
      { name: "Orange Mail", url: "https://mail.orange.fr/" }
    when "laposte.net"
      { name: "laposte.net", url: "https://www.laposte.net/" }
    when "wp.pl"
      { name: "WP Poczta", url: "https://poczta.wp.pl/" }
    when "o2.pl", "tlen.pl", "go2.pl", "prokonto.pl"
      { name: "Poczta o2", url: "https://poczta.o2.pl/" }
    when "onet.pl", "op.pl"
      { name: "Onet Poczta", url: "https://poczta.onet.pl/" }
    when "interia.pl", "interia.eu", "interia.com", "poczta.fm"
      { name: "Interia Poczta", url: "https://poczta.interia.pl/" }
    when "seznam.cz", "email.cz", "post.cz"
      { name: "Seznam Email", url: "https://email.seznam.cz/" }
    when "libero.it", "inwind.it", "iol.it", "giallo.it", "blu.it"
      { name: "Libero Mail", url: "https://login.libero.it/" }
    when "virgilio.it"
      { name: "Virgilio Mail", url: "https://login.virgilio.it/" }
    when "tuta.com", "tuta.io", "tutanota.com", "tutanota.de", "tutamail.com", "keemail.me"
      { name: "Tuta Mail", url: "https://app.tuta.com/" }
    end
  end
end
