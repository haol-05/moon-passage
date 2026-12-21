///|
/// Occurrences of one distinct query passage. hits preserve the report order,
/// so occurrences are grouped by reference_id and reference start.
#derive(Eq, Debug, ToJson)
pub(all) struct PassageGroup {
  query : TextSpan
  occurrences : Array[Match]
}

///|
pub fn PassageGroup::reference_count(self : PassageGroup) -> Int32 {
  let seen : Map[String, Unit] = Map([])
  for hit in self.occurrences {
    seen[hit.reference_id] = ()
  }
  seen.length()
}

///|
/// Group observed matches that have the same query span. The report is
/// already sorted by query start and end, so equal passages are adjacent and
/// groups come out in query order. A partial report groups the verified hits
/// that were produced before its budget ran out.
pub fn group_passages(report : LocateReport) -> Array[PassageGroup] {
  let groups : Array[PassageGroup] = []
  for hit in report.matches {
    let last = groups.length() - 1
    if last >= 0 && groups[last].query == hit.query {
      groups[last].occurrences.push(hit)
    } else {
      groups.push({ query: hit.query, occurrences: [hit], })
    }
  }
  groups
}
