# Hands-on labs

Use an isolated copy. Keep lab source out of release assets.

## A. Warm-up with Futures and parsing

Write a Dart test for a Future that returns a map containing a number in the subject slot. Parse it via `field<String>` and assert a typed error with the expected code. Change the fixture to a string and demonstrate the normal result.

## B. Filter through state and data

Add a category filter in a practice copy. Write a unit check for query serialization, an API check that case scope and pagination remain unchanged, and a widget check that resets to the first page on filter change. Use a provider override on the widget side and real PostgreSQL on the API side.

## C. Stream subscription lifecycle

In a standalone Dart fixture, create a broadcast stream and two subscriptions, each printing the same event. Dispose one subscription, then recreate it and prove the event count is correct. Explain why client subscription management cannot replace server idempotency. Keep the exercise separate from the P0 application.
