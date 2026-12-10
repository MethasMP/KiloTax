import '../../data/models/job_site.dart';
import '../../data/models/trade_persona.dart';
import '../../data/models/trip.dart';
import '../../data/models/vehicle_expense.dart';
import '../tracking/trade_poi_resolver.dart';

/// Immutable Evidence Graph snapshot used to synthesize an ATO-defensible
/// business purpose narrative for a single [Trip].
class EvidenceNarrativeContext {
  final Trip trip;
  final List<VehicleExpense> linkedExpenses;
  final JobSite? matchedJobSite;
  final TradePersona? persona;

  const EvidenceNarrativeContext({
    required this.trip,
    this.linkedExpenses = const [],
    this.matchedJobSite,
    this.persona,
  });
}

/// Synthesizes dynamic, non-repetitive, and ATO audit-proof Purpose descriptions.
/// Keeps UI descriptions clean & human (Apple standard) while generating rigorous,
/// context-rich legal narratives for accountants and tax auditors (ITAA 1997).
class PurposeSynthesizerService {
  /// Words or phrases rejected as vague or non-compliant under ATO audit standards
  /// unless sufficiently contextualized.
  static const Set<String> _vaguePurposes = {
    'work',
    'business',
    'job',
    'client',
    'meeting',
    'drive',
    'site visit',
    'errand',
  };

  /// Anti-vagueness validator: checks whether a purpose string meets ATO audit specificity.
  /// Rejects strings that are shorter than 5 characters or match vague keywords.
  static bool isValidBusinessPurpose(String purpose) {
    final trimmed = purpose.trim();
    if (trimmed.length < 5) {
      return false;
    }

    final lower = trimmed.toLowerCase();
    if (_vaguePurposes.contains(lower)) {
      return false;
    }

    return true;
  }

  /// Converts a front-end choice and destination into a legally substantiated ATO purpose description.
  /// Automatically connects to [TradePoiResolver] if a merchant (Bunnings, Reece, Middy's, Mitre 10, etc.)
  /// is matched either in the destination or purpose input.
  static String synthesize({
    required String selectedPurpose,
    required String? destination,
    bool bulkyToolsCarried = false,
    String? jobReference,
    TradePersona? persona,
  }) {
    final dest = (destination != null && destination.trim().isNotEmpty)
        ? destination.trim()
        : 'Jobsite';

    final jobSuffix = (jobReference != null && jobReference.trim().isNotEmpty)
        ? ' [Ref: ${jobReference.trim()}]'
        : '';

    final poiMatch = TradePoiResolver.resolve(dest, persona: persona) ??
        TradePoiResolver.resolve(selectedPurpose, persona: persona);

    final normalized = selectedPurpose.toLowerCase();

    final hasBulkyTools = bulkyToolsCarried ||
        (persona != null && persona.defaultBulkyToolsCarried);

    if (hasBulkyTools ||
        normalized.contains('tool') ||
        normalized.contains('heavy') ||
        normalized.contains('bulky')) {
      final tradeTag = persona != null ? ' (${persona.title})' : '';
      return 'Transit with essential heavy trade equipment (>20kg) to $dest per ITAA 1997 s 8-1$tradeTag$jobSuffix';
    }

    if (normalized.contains('suppl') ||
        normalized.contains('bunning') ||
        normalized.contains('material') ||
        poiMatch != null) {
      if (poiMatch != null) {
        return 'Trade consumables & parts procurement at ${poiMatch.merchantName} ($dest)$jobSuffix';
      }
      return 'Procurement of trade materials and consumables for $dest$jobSuffix';
    }

    if (normalized.contains('client') ||
        normalized.contains('job') ||
        normalized.contains('site') ||
        normalized.contains('work')) {
      return 'Client site visit & contract trade works at $dest (TR 95/34)$jobSuffix';
    }

    if (normalized.contains('personal') || normalized.contains('private')) {
      return 'Personal journey';
    }

    return '$selectedPurpose - $dest$jobSuffix';
  }

  /// Synthesizes a specific, non-repetitive, ATO-defensible purpose narrative
  /// from the full Evidence Graph ([Trip], linked [VehicleExpense]s, matched
  /// [JobSite], [TradePoiResolver], and [TradePersona]).
  /// Always satisfies [isValidBusinessPurpose] for business trips.
  static String synthesizeFromEvidenceGraph(EvidenceNarrativeContext ctx) {
    final trip = ctx.trip;
    if (!trip.isBusiness) {
      return 'Personal journey';
    }

    final site = ctx.matchedJobSite;
    final persona = ctx.persona;
    final activeExpenses =
        ctx.linkedExpenses.where((e) => !e.isDeleted).toList(growable: false);

    final explicitBulky = trip.review['bulkyToolsCarried'];
    final lowerPurpose = trip.purpose.toLowerCase();
    final hasBulkyTools = explicitBulky is bool
        ? explicitBulky
        : (lowerPurpose.contains('bulky tool') ||
            lowerPurpose.contains('heavy trade equipment') ||
            lowerPurpose.contains('>20kg'));

    // Resolve destination & JobSite label
    final siteName = site != null && site.name.trim().isNotEmpty
        ? site.name.trim()
        : null;
    final siteAddress = site != null && site.address.trim().isNotEmpty
        ? site.address.trim()
        : null;
    final tripDest = trip.destinationAddress != null &&
            trip.destinationAddress!.trim().isNotEmpty
        ? trip.destinationAddress!.trim()
        : null;

    String locationPhrase;
    if (siteName != null && siteAddress != null) {
      locationPhrase = siteAddress.toLowerCase().contains(siteName.toLowerCase())
          ? siteAddress
          : '$siteName ($siteAddress)';
    } else if (siteName != null) {
      locationPhrase = siteName;
    } else if (siteAddress != null) {
      locationPhrase = siteAddress;
    } else if (tripDest != null) {
      locationPhrase = tripDest;
    } else {
      locationPhrase = 'client jobsite';
    }

    // Resolve TradePoiResolver match from destination, site, purpose, or linked receipts
    TradePoiMatch? poiMatch =
        TradePoiResolver.resolve(tripDest, persona: persona) ??
            TradePoiResolver.resolve(siteName, persona: persona) ??
            TradePoiResolver.resolve(siteAddress, persona: persona) ??
            TradePoiResolver.resolve(trip.purpose, persona: persona);
    if (poiMatch == null) {
      for (final exp in activeExpenses) {
        poiMatch = TradePoiResolver.resolve(exp.supplier, persona: persona) ??
            TradePoiResolver.resolve(exp.notes, persona: persona);
        if (poiMatch != null) break;
      }
    }

    final tradeTag = persona != null ? ' (${persona.title})' : '';
    final effectiveJobRef = (trip.jobReference != null &&
            trip.jobReference!.trim().isNotEmpty)
        ? trip.jobReference!.trim()
        : (site?.projectCode != null && site!.projectCode!.trim().isNotEmpty
            ? site.projectCode!.trim()
            : null);
    final refSuffix =
        effectiveJobRef != null ? ' [Ref: $effectiveJobRef]' : '';

    // Build primary action clause
    final String primaryClause;
    if (hasBulkyTools) {
      primaryClause =
          'Transport of bulky trade tools (>20kg, ITAA 1997 s 8-1 / TR 2021/1) to $locationPhrase$tradeTag';
    } else if (poiMatch != null) {
      final atLocation = locationPhrase
              .toLowerCase()
              .contains(poiMatch.merchantName.toLowerCase())
          ? locationPhrase
          : '${poiMatch.merchantName} ($locationPhrase)';
      primaryClause =
          'Trade consumables & materials procurement at $atLocation$tradeTag';
    } else if (site != null) {
      final clientPart = site.clientName.trim().isNotEmpty &&
              site.clientName.trim().toLowerCase() != 'client' &&
              !locationPhrase
                  .toLowerCase()
                  .contains(site.clientName.trim().toLowerCase())
          ? ' for ${site.clientName.trim()}'
          : '';
      primaryClause =
          'Client site contract works at $locationPhrase$clientPart$tradeTag (ATO TR 95/34)';
    } else {
      primaryClause =
          'Business trade travel to $locationPhrase$tradeTag per ITAA 1997 s 28-125';
    }

    // Build linked receipt corroboration clause
    String receiptClause = '';
    if (activeExpenses.isNotEmpty) {
      final primary = activeExpenses.first;
      final merchant = (primary.supplier != null &&
              primary.supplier!.trim().isNotEmpty)
          ? primary.supplier!.trim()
          : (poiMatch?.merchantName ?? primary.category.displayName);
      final totalGross = activeExpenses.fold<double>(
        0.0,
        (sum, e) => sum + (e.amount.isFinite ? e.amount : 0.0),
      );
      final invoiceRef = (primary.invoiceNumber != null &&
              primary.invoiceNumber!.trim().isNotEmpty)
          ? primary.invoiceNumber!.trim()
          : (primary.receiptAudit?.ocrInvoiceNumber != null &&
                  primary.receiptAudit!.ocrInvoiceNumber!.trim().isNotEmpty
              ? primary.receiptAudit!.ocrInvoiceNumber!.trim()
              : null);
      final refPart = invoiceRef != null
          ? ', Inv #$invoiceRef'
          : (primary.receiptPath != null && primary.receiptPath!.isNotEmpty
              ? ', Receipt #${primary.id}'
              : '');
      final extraCount = activeExpenses.length > 1
          ? ' (+${activeExpenses.length - 1} more)'
          : '';
      receiptClause =
          ' — corroborated by $merchant receipt (\$${totalGross.toStringAsFixed(2)} AUD$refPart)$extraCount';
    }

    final result = '$primaryClause$receiptClause$refSuffix'.trim();
    if (!isValidBusinessPurpose(result)) {
      return 'Business trade journey to $locationPhrase per ITAA 1997 s 28-125$refSuffix';
    }
    return result;
  }

  /// Returns a clean, human-friendly 2-word label for the UI (Apple Human Interface Guidelines)
  static String getHumanLabel(String rawPurpose) {
    final lower = rawPurpose.toLowerCase();
    if (lower.contains('tool') ||
        lower.contains('heavy') ||
        lower.contains('bulky')) {
      return 'Tool Transport';
    }
    if (lower.contains('suppl') ||
        lower.contains('bunning') ||
        lower.contains('material')) {
      return 'Supplies Run';
    }
    if (lower.contains('personal') || lower.contains('private')) {
      return 'Personal';
    }
    return 'Client Site';
  }
}
