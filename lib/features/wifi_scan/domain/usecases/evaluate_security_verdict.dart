import '../entities/security_check.dart';
import '../entities/security_verdict.dart';
import '../entities/wifi_info.dart';

/// Decides [SecurityVerdict] from the measurements. Pure and synchronous, so
/// every rule below is unit-tested without a device.
///
/// ## Rules, in order
///
/// 1. Any critical failure makes the network [VerdictLevel.notSecure]:
///    an open or WEP link, a TLS certificate this device rejects, DNS answers
///    for a real domain that point somewhere else, or an evil twin that mixes
///    open and encrypted access points under one name. A TLS or DNS result
///    counts only when it was measured over this Wi-Fi: through a VPN or over
///    another network it describes that path, and rule 3 names the path
///    instead.
/// 2. A captive portal comes next. Before sign-in, a portal intercepts DNS
///    and HTTPS by design, so a TLS or DNS failure behind it says nothing
///    about the network after sign-in: those are not counted as critical, and
///    the verdict is [VerdictLevel.inconclusive] until the user signs in. An
///    open link behind the portal is still critical, because it is measured
///    from the radio, not from the portal's answers.
/// 3. If a check the verdict needs could not be measured, it is
///    [VerdictLevel.inconclusive], even when warnings were also found: a
///    "caution" would imply that nothing worse was ruled out, and the
///    unmeasured check might be the worse thing. The warnings stay listed as
///    reasons. The verdict needs encryption, the TLS certificate, DNS
///    integrity and the captive-portal probe. Evil-twin detection is not
///    required, because iOS cannot list access points at all; latency is not
///    a security property and never affects the verdict. When the path
///    probes travelled over another network, such as mobile data, or through
///    a VPN, they could not test this Wi-Fi at all, even where they passed:
///    the reason names the path instead of blaming the network for blocking
///    them. When a VPN was on and the route went unread, they may have gone
///    through it, so their passes cannot vouch for this Wi-Fi either.
/// 4. Any warning makes it [VerdictLevel.caution].
/// 5. Otherwise it is [VerdictLevel.secure].
///
/// A VPN tunnel does not make the network better or worse: the network is
/// what it is. It adds a reason saying the traffic is protected anyway. When
/// the path probes went through the tunnel, though, they tested the tunnel's
/// path, so a sign-in page or an interceptor on the Wi-Fi was invisible to
/// them: the answer is inconclusive, as it is when they went over mobile
/// data.
///
/// Beside a critical finding, no line advises turning a protection off to
/// scan again: not the VPN path lines, and not the strict Private DNS line.
/// A new scan cannot lift "not secure", so that advice would only remove
/// protection, and the level does not depend on those lines then. The
/// mobile-data line stays, because its advice removes no protection.
abstract final class EvaluateSecurityVerdict {
  static SecurityVerdict evaluate({
    required List<SecurityCheck> checks,
    required WifiInfo wifiInfo,
  }) {
    SecurityCheck? of(SecurityCheckKind kind) {
      for (final check in checks) {
        if (check.kind == kind) return check;
      }
      return null;
    }

    final encryption = of(SecurityCheckKind.encryption);
    final evilTwin = of(SecurityCheckKind.evilTwin);
    final portal = of(SecurityCheckKind.captivePortal);
    final dns = of(SecurityCheckKind.dns);
    final tls = of(SecurityCheckKind.tls);
    final vpn = of(SecurityCheckKind.vpn);
    final proxy = of(SecurityCheckKind.proxy);
    final downgrade = of(SecurityCheckKind.httpsDowngrade);

    final critical = <VerdictReason>[];
    final warnings = <VerdictReason>[];
    final unknowns = <VerdictReason>[];
    final context = <VerdictReason>[];

    void add(VerdictReasonCode code, FindingSeverity severity,
        SecurityCheckKind kind) {
      (severity == FindingSeverity.critical ? critical : warnings).add(
        VerdictReason(
          code,
          severity == FindingSeverity.critical
              ? VerdictTone.critical
              : VerdictTone.warning,
          kind: kind,
        ),
      );
    }

    // A portal check that was never emitted is not a portal found; it is a
    // required check missing, and the "what stops a confident answer" step
    // below makes the verdict inconclusive for it.
    final portalPresent = portal != null && portal.failed;

    // Which way the path probes went decides what their results can say
    // about this Wi-Fi, so it is read before any of them is counted.
    final probePath = wifiInfo.probePath;
    final throughVpn = probePath == ProbePath.vpn;
    final overOtherNetwork = probePath == ProbePath.otherNetwork;
    final offPath = throughVpn || overOtherNetwork;
    final vpnOn = vpn != null && vpn.present == true;

    // ── Encryption, read from the radio ─────────────────────────────────────
    if (encryption != null) {
      final tier = wifiInfo.securityTier;
      if (encryption.failed) {
        final code = switch (tier) {
          WifiSecurityTier.wep => VerdictReasonCode.wepEncryption,
          WifiSecurityTier.wpa => VerdictReasonCode.wpaTkipEncryption,
          _ => VerdictReasonCode.openNetwork,
        };
        final fallback = tier == WifiSecurityTier.wpa
            ? FindingSeverity.warning
            : FindingSeverity.critical;
        add(code, encryption.severity ?? fallback, SecurityCheckKind.encryption);
      } else if (encryption.passed && tier == WifiSecurityTier.owe) {
        add(VerdictReasonCode.enhancedOpen, FindingSeverity.warning,
            SecurityCheckKind.encryption);
      } else if (encryption.passed && encryption.ungraded) {
        // With no version reported, legacy WPA is not ruled out, so neither
        // line may promise WPA2 or WPA3. An 802.1X link gets its own line:
        // it has no password, and usually no router of the user's own.
        context.add(VerdictReason(
          switch (tier) {
            WifiSecurityTier.enterprise ||
            WifiSecurityTier.enterprise192 =>
              VerdictReasonCode.enterpriseVersionUndisclosed,
            _ => VerdictReasonCode.personalVersionUndisclosed,
          },
          VerdictTone.info,
          kind: SecurityCheckKind.encryption,
        ));
      } else if (!encryption.passed) {
        // Could not run — or came back as a readout rather than a verdict,
        // which cannot vouch for the link either.
        unknowns.add(VerdictReason(
          switch (encryption.cause) {
            UnavailableCause.permission =>
              VerdictReasonCode.encryptionNeedsPermission,
            UnavailableCause.network => VerdictReasonCode.checksBlocked,
            UnavailableCause.platform ||
            UnavailableCause.device ||
            UnavailableCause.notOverWifi ||
            null =>
              VerdictReasonCode.encryptionUnreadable,
          },
          VerdictTone.unknown,
          kind: SecurityCheckKind.encryption,
        ));
      }
    } else {
      unknowns.add(const VerdictReason(
        VerdictReasonCode.encryptionUnreadable,
        VerdictTone.unknown,
        kind: SecurityCheckKind.encryption,
      ));
    }

    // ── Evil twin ───────────────────────────────────────────────────────────
    if (evilTwin != null && evilTwin.failed) {
      final severity = evilTwin.severity ?? FindingSeverity.critical;
      add(
        severity == FindingSeverity.critical
            ? VerdictReasonCode.evilTwin
            : VerdictReasonCode.evilTwinSuspicious,
        severity,
        SecurityCheckKind.evilTwin,
      );
    }

    // ── Path checks: meaningless behind an unsigned portal or off the Wi-Fi ─
    // Behind a portal they measured the portal. Through a VPN or over another
    // network they measured that path, so an interceptor or a filter they ran
    // into was not this Wi-Fi's doing, and the path line below already
    // explains them. The routing step reports such probes as not over Wi-Fi;
    // this guard keeps a failure that arrives anyway off the Wi-Fi's record.
    // The portal check is not set aside on those paths: a failure there comes
    // from the system's own flags for the Wi-Fi.
    if (!portalPresent && !offPath) {
      if (tls != null && tls.failed) {
        add(VerdictReasonCode.tlsIntercepted,
            tls.severity ?? FindingSeverity.critical, SecurityCheckKind.tls);
      }
      if (dns != null && dns.failed) {
        final severity = dns.severity ?? FindingSeverity.critical;
        add(
          severity == FindingSeverity.critical
              ? VerdictReasonCode.dnsRedirected
              : VerdictReasonCode.dnsTampering,
          severity,
          SecurityCheckKind.dns,
        );
      }
      // Not one of the checks a confident answer waits for: when it could
      // not run, the answer stands on the others. A content filter's block
      // page looks the same as an attack here, so it is a warning unless the
      // probe itself says otherwise.
      if (downgrade != null && downgrade.failed) {
        add(VerdictReasonCode.httpsDowngrade,
            downgrade.severity ?? FindingSeverity.warning,
            SecurityCheckKind.httpsDowngrade);
      }
    }

    if (proxy != null && proxy.informational && proxy.present == true) {
      add(VerdictReasonCode.proxyInUse, FindingSeverity.warning,
          SecurityCheckKind.proxy);
    }

    // A new scan cannot lift "not secure", so once something critical was
    // found, a line whose advice is to turn a protection off and scan again
    // would only take that protection away. Those lines are left out then;
    // the level does not depend on them.
    final foundCritical = critical.isNotEmpty;

    // ── What stops a confident answer ───────────────────────────────────────
    // Strict mode only, where the user named a provider. In automatic mode
    // the lookups still go to this network's DNS server, so it is tested.
    final privateDnsServer = wifiInfo.privateDnsServer;
    final strictPrivateDns = wifiInfo.privateDnsActive == true &&
        privateDnsServer != null &&
        privateDnsServer.trim().isNotEmpty;

    var blocked = false;
    var notOverWifi = false;
    var certificatesOutOfDate = false;
    var dnsThroughPrivateDns = false;
    for (final check in [tls, dns, portal]) {
      // Only a pass or a failure vouches for anything; a check with no
      // verdict, whatever its status, leaves the answer open.
      if (check == null || check.isVerdict) continue;
      switch ((check.kind, check.cause)) {
        // It took another path, so this Wi-Fi neither blocked it nor showed
        // it a certificate: not "blocked", and not a clock problem.
        case (_, UnavailableCause.notOverWifi):
          notOverWifi = true;
        // Only the certificate check reads dates. They come from the
        // network, like the plain-HTTP Date header they are compared with,
        // so this means "the clock or the network", never proof that the
        // phone is at fault.
        case (SecurityCheckKind.tls, UnavailableCause.device):
          certificatesOutOfDate = true;
        // The probe reached the user's own provider, so this network's DNS
        // server was never asked.
        case (SecurityCheckKind.dns, UnavailableCause.device)
            when strictPrivateDns:
          dnsThroughPrivateDns = true;
        // Anything else has no line of its own. Like a platform or a
        // permission limit, it leaves a probe the answer needs unfinished.
        default:
          blocked = true;
      }
    }
    // A required check that was never emitted cannot vouch for the network.
    if (tls == null || dns == null || portal == null) blocked = true;

    // Off this Wi-Fi's path, one path line stands in for all the lines
    // below. Otherwise they always come in this order: certificates, Private
    // DNS, off this Wi-Fi, maybe through the VPN, then blocked. The
    // encryption line, added above, comes before them, and the portal line,
    // added last, leads them all.
    if (offPath) {
      // The route explains every path check at once. Probes that went
      // through the tunnel or over mobile data tested that path, so their
      // passes vouch for nothing here, and nothing they ran into there was
      // this Wi-Fi's doing: no "blocked" line and no clock line. The VPN
      // line says to turn the VPN off, so it is left out beside a critical
      // finding; the mobile-data line asks for nothing of the kind.
      if (overOtherNetwork) {
        unknowns.add(const VerdictReason(
            VerdictReasonCode.checksOffWifi, VerdictTone.unknown));
      } else if (!foundCritical) {
        unknowns.add(const VerdictReason(
            VerdictReasonCode.checksThroughVpn, VerdictTone.unknown,
            kind: SecurityCheckKind.vpn));
      }
    } else {
      // A sign-in page can serve an out-of-date certificate of its own, and
      // the portal's line already says the checks met the portal.
      if (certificatesOutOfDate && !portalPresent) {
        unknowns.add(const VerdictReason(
            VerdictReasonCode.deviceClockWrong, VerdictTone.unknown,
            kind: SecurityCheckKind.tls));
      }
      // Left out beside a critical finding: its advice is to turn Private
      // DNS off and scan again.
      if (dnsThroughPrivateDns && !foundCritical) {
        unknowns.add(const VerdictReason(
            VerdictReasonCode.dnsThroughPrivateDns, VerdictTone.unknown,
            kind: SecurityCheckKind.dns));
      }
      // The path is unknown, or says Wi-Fi while a probe says otherwise:
      // the probe's own report is the more specific evidence.
      if (notOverWifi) {
        unknowns.add(const VerdictReason(
            VerdictReasonCode.checksOffWifi, VerdictTone.unknown));
      }
      // The route went unread while a VPN was on. iOS gives up on its path
      // monitor after a short wait, and it does not name an interface it
      // calls "other"; a full-tunnel VPN may then have carried the probes.
      // Their passes may describe the tunnel's path, so they cannot vouch
      // for this Wi-Fi. Left out beside a critical finding: its advice is to
      // turn the VPN off and scan again.
      if (probePath == null && vpnOn && !foundCritical) {
        unknowns.add(const VerdictReason(
            VerdictReasonCode.checksMayUseVpn, VerdictTone.unknown,
            kind: SecurityCheckKind.vpn));
      }
      if (blocked &&
          !unknowns.any((r) => r.code == VerdictReasonCode.checksBlocked)) {
        unknowns.add(const VerdictReason(
            VerdictReasonCode.checksBlocked, VerdictTone.unknown));
      }
    }

    // ── Context ─────────────────────────────────────────────────────────────
    if (vpnOn) {
      context.insert(
          0,
          const VerdictReason(VerdictReasonCode.vpnActive, VerdictTone.positive,
              kind: SecurityCheckKind.vpn));
    }
    // Automatic mode only: the lookups still go to this network's DNS
    // server, encrypted on the way. In strict mode that server is not used
    // at all, so the line would describe nothing that happened.
    if (wifiInfo.privateDnsActive == true && !strictPrivateDns) {
      context.add(const VerdictReason(
          VerdictReasonCode.privateDns, VerdictTone.positive,
          kind: SecurityCheckKind.dns));
    }
    if (wifiInfo.wpsAdvertised == true) {
      context.add(const VerdictReason(
          VerdictReasonCode.wpsAdvertised, VerdictTone.info,
          kind: SecurityCheckKind.encryption));
    }

    if (portalPresent) {
      // Said whatever the level: an open hotspot is not secure AND still
      // needs a sign-in before anything else here means much.
      unknowns.insert(
          0,
          const VerdictReason(
              VerdictReasonCode.captivePortal, VerdictTone.warning,
              kind: SecurityCheckKind.captivePortal));
      // Behind the portal the path checks measured the portal, so a blocked
      // probe there is expected and not worth a second line. Only the path
      // checks' line goes: encryption is read from the radio, not through
      // the portal, so its own reason stays.
      unknowns.removeWhere((r) =>
          r.code == VerdictReasonCode.checksBlocked && r.kind == null);
    }

    // ── Level ───────────────────────────────────────────────────────────────
    final VerdictLevel level;
    if (critical.isNotEmpty) {
      level = VerdictLevel.notSecure;
    } else if (portalPresent || unknowns.isNotEmpty) {
      level = VerdictLevel.inconclusive;
    } else if (warnings.isNotEmpty) {
      level = VerdictLevel.caution;
    } else {
      level = VerdictLevel.secure;
    }

    return SecurityVerdict(
      level: level,
      reasons: List.unmodifiable(
          <VerdictReason>[...critical, ...warnings, ...unknowns, ...context]),
    );
  }
}
