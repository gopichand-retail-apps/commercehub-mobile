# Debugging and DevTools

On a synthetic debug run, place breakpoints in `CreateScreen._save`, `CasesRepository.submit` and `ApiClient.request`. Watch the local draft, operation ID and DTO shape. Keep the bearer token and credentials out of exported debugging data.

1. Inspector shows the widget tree, constraints, focus and split view. Compare 320 and 1024 dp sizes.
2. Network view can show request timing. Compare elapsed request time with the API's sanitized duration and correlation ID.
3. Test recovery by stopping the task-owned API after opening the create form, submitting, restoring the API and using Check submission. Observe that the pending key stays stable. The widget fixture also simulates a commit followed by a lost response.
4. When inspecting memory, remove the case view, sign out and verify stale provider data is no longer displayed. Platform storage cleanup is separate from heap reachability.

Common mistake: reprovisioning the operation ID after a timeout. Inspect the stored draft and replay the original key. [Flutter DevTools](https://docs.flutter.dev/tools/devtools/overview)
