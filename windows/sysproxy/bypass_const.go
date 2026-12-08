package sysproxy

// Bypass: tailnet (100.x, *.ts.net), LAN, loopback, single-label names. WinINet ProxyOverride syntax.
const Bypass = "localhost;127.*;10.*;172.16.*;172.17.*;172.18.*;172.19.*;172.2*;172.30.*;172.31.*;192.168.*;169.254.*;100.*;*.ts.net;*.local;<local>"
