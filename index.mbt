///|
priv struct Posting {
  document : Int32
  start : Int32
}

///|
pub struct PassageIndex {
  priv documents : Array[Document]
  priv texts : Array[PreparedText]
  priv document_ids : Map[String, Int32]
  priv postings : Map[UInt32, Array[Posting]]
  priv seed_length : Int32
  priv leading_factor : UInt32
  priv mode : TextMode
  priv limits : IndexLimits
  priv mut stats : IndexStats
}

///|
// Positions stay sorted by document ID and start. Hashes only select
// candidates. Matching always checks the original comparison units.
let seed_base : UInt32 = 1_000_003U

///|
fn seed_value(unit : Int32) -> UInt32 {
  unit.reinterpret_as_uint() + 1U
}

///|
fn initial_seed(units : Array[Int32], length : Int32) -> UInt32 {
  let mut hash = 0U
  for i in 0..<length {
    hash = hash * seed_base + seed_value(units[i])
  }
  hash
}

///|
fn roll_seed(
  hash : UInt32,
  outgoing : Int32,
  incoming : Int32,
  factor : UInt32,
) -> UInt32 {
  (hash - seed_value(outgoing) * factor) * seed_base + seed_value(incoming)
}

///|
fn validate_document(
  document : Document,
  max_utf16 : Int32,
) -> Unit raise PassageError {
  guard !document.id.is_empty() else { raise EmptyDocumentId }
  guard document.text.length() <= max_utf16 else {
    raise DocumentTooLong(document.id, max_utf16)
  }
}

///|
pub fn build_index(
  references : ArrayView[Document],
  seed_length~ : Int32 = 6,
  mode~ : TextMode = Exact,
  limits~ : IndexLimits = default_index_limits(),
) -> PassageIndex raise PassageError {
  guard seed_length > 0 && seed_length <= 256 else {
    raise InvalidSeedLength(seed_length)
  }
  guard limits.max_documents > 0 &&
    limits.max_document_utf16 > 0 &&
    limits.max_document_utf16 <= max_safe_utf16 &&
    limits.max_corpus_utf16 > 0 &&
    limits.max_corpus_utf16 <= max_safe_utf16 else {
    raise InvalidLimits
  }
  guard references.length() <= limits.max_documents else {
    raise DocumentLimit(limits.max_documents)
  }
  let documents = references.to_owned()
  documents.sort_by(fn(a, b) { a.id.compare(b.id) })
  let document_ids : Map[String, Int32] = Map([])
  let mut original_utf16 = 0
  for i in 0..<documents.length() {
    let document = documents[i]
    validate_document(document, limits.max_document_utf16)
    guard !document_ids.contains(document.id) else {
      raise DuplicateDocumentId(document.id)
    }
    document_ids[document.id] = i
    guard document.text.length() <= limits.max_corpus_utf16 - original_utf16 else {
      raise CorpusTooLong(limits.max_corpus_utf16)
    }
    original_utf16 += document.text.length()
  }
  let texts = []
  let postings : Map[UInt32, Array[Posting]] = Map([])
  let mut leading_factor = 1U
  for _ in 1..<seed_length {
    leading_factor *= seed_base
  }
  let mut comparison_units = 0
  let mut posting_count = 0
  for document in 0..<documents.length() {
    let prepared = prepare(documents[document], mode)
    texts.push(prepared)
    let units = prepared.units
    comparison_units += units.length()
    if units.length() < seed_length {
      continue
    }
    let last = units.length() - seed_length
    posting_count += last + 1
    let mut hash = initial_seed(units, seed_length)
    for start in 0..<=last {
      let posting = { document, start, }
      match postings.get(hash) {
        Some(bucket) => bucket.push(posting)
        None => postings[hash] = [posting]
      }
      if start < last {
        hash = roll_seed(
          hash,
          units[start],
          units[start + seed_length],
          leading_factor,
        )
      }
    }
  }
  {
    documents,
    texts,
    document_ids,
    postings,
    seed_length,
    leading_factor,
    mode,
    limits,
    stats: {
      documents: documents.length(),
      comparison_units,
      original_utf16,
      distinct_seed_hashes: postings.length(),
      postings: posting_count,
    },
  }
}

///|
pub fn PassageIndex::stats(self : PassageIndex) -> IndexStats {
  self.stats
}
