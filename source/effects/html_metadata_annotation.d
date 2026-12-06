/// Shared internal source annotation over an already parsed, borrowed tree.
/// No stage registration or independent public metadata authority.
module effects.html_metadata_annotation;

import domain.document_metadata : DocumentMetadata, StandardMetadataKey;
import effects.html_metadata : MetadataField, extractHtmlMetadata;
import effects.html_tree : HtmlTree;

/// The annotation operation's static implementation-key literal, used as every written
/// field's `sourceStage` provenance (#285's flagged minimal option: no
/// per-job-instance provenance mechanism in this slice).
enum htmlMetadataAnnotateStageKeyV1 = "html-metadata-annotate";

/// Extension-field keys for the issue #476 additions (see the module doc
/// comment for why these are extension fields, not standard keys).
enum htmlMetadataAnnotateSiteNameKeyV1 = "site-name";
enum htmlMetadataAnnotateDescriptionKeyV1 = "description";
enum htmlMetadataAnnotateLicenseKeyV1 = "license";
/// Publication is the standard date; modification remains a distinct extension.
enum htmlMetadataAnnotateModifiedDateKeyV1 = "modified-date";
/// Optional explicit source metadata, distinct from site-name/language-id.
enum htmlMetadataAnnotatePublisherNameKeyV1 = "publisher-name";
enum htmlMetadataAnnotateDeclaredLanguageKeyV1 = "declared-language";

/// Only a "selected" field is written; every other status (absent, invalid,
/// ambiguous, overflow) leaves that standard key unset, matching #285's
/// first-slice "final decided value only" decision.
private DocumentMetadata annotateSelected(DocumentMetadata metadata,
        StandardMetadataKey key, const ref MetadataField field) pure {
    if (field.status != "selected") return metadata;
    return metadata.withStandardField(key, field.value.idup,
        htmlMetadataAnnotateStageKeyV1);
}

/// Same "selected only" decision as `annotateSelected`, for an issue #476
/// field published as a `document-metadata:v1` extension field instead of a
/// standard key (see the module doc comment).
private DocumentMetadata annotateSelectedExtension(DocumentMetadata metadata,
        string extensionKey, const ref MetadataField field) pure {
    if (field.status != "selected") return metadata;
    return metadata.withExtensionField(extensionKey,
        cast(immutable(ubyte)[]) field.value.idup, htmlMetadataAnnotateStageKeyV1);
}

/// Reuse the exact annotate-stage selection and provenance for a parsed tree.
/// Package visibility keeps this a trusted internal extraction seam, not a
/// second public metadata authority. The input tree remains borrowed; all
/// resulting metadata is independently owned.
package DocumentMetadata annotateHtmlMetadataFromTree(DocumentMetadata metadata,
        const ref HtmlTree tree, string trustedSourceUrl = null,
        bool includeSourceIdentity = false, bool reconcileSourceEvidence = false,
        bool reconcileOwnedMetadata = false) pure {
    auto extracted = extractHtmlMetadata(tree, trustedSourceUrl, reconcileSourceEvidence,
        reconcileOwnedMetadata);
    metadata = annotateSelected(metadata, StandardMetadataKey.title, extracted.title);
    metadata = annotateSelected(metadata, StandardMetadataKey.author, extracted.author);
    metadata = annotateSelected(metadata, StandardMetadataKey.date, extracted.date);
    metadata = annotateSelected(metadata, StandardMetadataKey.url, extracted.url);
    metadata = annotateSelectedExtension(metadata, htmlMetadataAnnotateSiteNameKeyV1,
        extracted.siteName);
    metadata = annotateSelectedExtension(metadata, htmlMetadataAnnotateDescriptionKeyV1,
        extracted.description);
    metadata = annotateSelectedExtension(metadata, htmlMetadataAnnotateLicenseKeyV1,
        extracted.rights);
    metadata = annotateSelectedExtension(metadata, htmlMetadataAnnotateModifiedDateKeyV1,
        extracted.modifiedDate);
    if (includeSourceIdentity) {
        metadata = annotateSelectedExtension(metadata, htmlMetadataAnnotatePublisherNameKeyV1,
            extracted.publisherName);
        metadata = annotateSelectedExtension(metadata, htmlMetadataAnnotateDeclaredLanguageKeyV1,
            extracted.declaredLanguage);
    }
    return metadata;
}
