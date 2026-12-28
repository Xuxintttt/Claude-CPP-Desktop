function FindProxyForURL(url, host) {
    var h = host.toLowerCase().replace(/[.]$/, "");
    if (/(^|[.])(claude[.]ai|claude[.]com|anthropic[.]com|claudeusercontent[.]com|claudeusercontent[.]net|claude[.]site|claudeassets[.]com|anthropicusercontent[.]com|claudeusercontent[.]ai|hcaptcha[.]com|hcaptcha[.]net|challenges[.]cloudflare[.]com)$/.test(h)) {
        return "PROXY 127.0.0.1:38483";
    }
    return "DIRECT";
}
