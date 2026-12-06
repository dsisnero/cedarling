// Permit a principal to update an issue it owns. `principal.sub` and
// `resource.sub` come from the entity data sent with the request.
@id("allow-update-own-issue")
permit(
  principal is Jans::TestPrincipal,
  action == Jans::Action::"UpdateTestPrincipal",
  resource is Jans::Issue
)
when {
  principal.sub == resource.sub
};
