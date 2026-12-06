// Explicit deny always wins over any permit, so a request against an issue
// owned by someone else is denied even if another policy allows it.
@id("deny-update-other-issue")
forbid(
  principal is Jans::TestPrincipal,
  action == Jans::Action::"UpdateTestPrincipal",
  resource is Jans::Issue
)
when {
  principal.sub != resource.sub
};
