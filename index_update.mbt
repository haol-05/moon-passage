///|
/// Append documents to an existing index without rebuilding earlier
/// postings. The batch is validated in full first: a duplicate, oversized or
/// malformed document leaves the index unchanged. New documents keep caller
/// order, so complete results still sort by reference_id while truncated
/// reports may prefer earlier appended references. Existing document indices,
/// ids and statistics remain valid and only grow.
pub fn PassageIndex::add_documents(
  self : PassageIndex,
  references : ArrayView[Document],
) -> Unit raise PassageError {
  if references.length() == 0 {
    return
  }
  let start_index = self.documents.length()
  guard references.length() <= self.limits.max_documents - start_index else {
    raise DocumentLimit(self.limits.max_documents)
  }
  let pending_documents : Array[Document] = []
  let pending_texts : Array[PreparedText] = []
  let pending_ids : Map[String, Unit] = Map([])
  let mut added_utf16 = 0
  for document in references {
    validate_document(document, self.limits.max_document_utf16)
    guard !self.document_ids.contains(document.id) &&
      !pending_ids.contains(document.id) else {
      raise DuplicateDocumentId(document.id)
    }
    guard document.text.length() <=
      self.limits.max_corpus_utf16 - self.stats.original_utf16 - added_utf16 else {
      raise CorpusTooLong(self.limits.max_corpus_utf16)
    }
    let prepared = prepare(document, self.mode)
    pending_ids[document.id] = ()
    pending_documents.push(document)
    pending_texts.push(prepared)
    added_utf16 += document.text.length()
  }
  let seed_length = self.seed_length
  let factor = self.leading_factor
  let mut added_units = 0
  let mut added_postings = 0
  for offset in 0..<pending_documents.length() {
    let document = pending_documents[offset]
    let prepared = pending_texts[offset]
    let document_index = start_index + offset
    self.documents.push(document)
    self.texts.push(prepared)
    self.document_ids[document.id] = document_index
    let units = prepared.units
    added_units += units.length()
    if units.length() < seed_length {
      continue
    }
    let last = units.length() - seed_length
    added_postings += last + 1
    let mut hash = initial_seed(units, seed_length)
    for start in 0..<=last {
      let posting = { document: document_index, start, }
      match self.postings.get(hash) {
        Some(bucket) => bucket.push(posting)
        None => self.postings[hash] = [posting]
      }
      if start < last {
        hash = roll_seed(hash, units[start], units[start + seed_length], factor)
      }
    }
  }
  self.stats = {
    documents: self.stats.documents + pending_documents.length(),
    comparison_units: self.stats.comparison_units + added_units,
    original_utf16: self.stats.original_utf16 + added_utf16,
    distinct_seed_hashes: self.postings.length(),
    postings: self.stats.postings + added_postings,
  }
}
