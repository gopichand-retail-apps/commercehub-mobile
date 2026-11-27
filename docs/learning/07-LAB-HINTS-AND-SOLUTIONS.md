# Lab hints and solutions

Open this after attempting the [labs](06-HANDS-ON-LABS.md).

- **A hint:** the generic must match the declared field type. **Solution:** assert `throwsA(isA<ApiFailure>())` for `field<String>({'subject': 7}, 'subject')`, and use `await expectLater(future, ...)` when the parser runs in a Future.
- **B hint:** a cursor must bind every filter. **Solution outline:** extend filter, query parser and HMAC input together. Apply category in the SQL predicate before pagination. Invalidate the previous generation in the controller and verify both repeated and changed filters.
- **C hint:** cancel the subscription returned from `listen`. **Solution outline:** call `await sub.cancel()` before attaching its replacement, deliver another event, assert the call counts and close the controller. For a Flutter widget, bind cleanup to the same lifecycle that owns the listener.
