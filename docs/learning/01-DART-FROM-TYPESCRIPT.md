# Dart for a TypeScript developer

Read [Dart language](https://dart.dev/language) and [async/await](https://dart.dev/libraries/async/async-await). The Flutter app uses immutable typed DTOs, sound null safety and runtime parsing.

Start with `field<T>` and `enumField<E extends Enum>` in [api.dart](../../mobile/lib/shared/api.dart). A TypeScript assertion only changes the static view of a result. Here the Dart generic check validates runtime shape. `CaseSummary.fromJson` names each field and its accepted type. Null in `orderReference` is deliberate while a missing field is rejected.

```dart
final name = field<String>(jsonObject(response), 'subject');
final recent = timestamp(jsonObject(response), 'updatedAt');
```

A Dart Future delivers one value or an error. A Stream models a series of values and returns a cancelable subscription. Streams are a lab topic for this slice. Verify your parser rejects a number where the case subject should be a string. Set a breakpoint in `field<T>`, inspect the value, and explain where its type comes from. [Lab A](06-HANDS-ON-LABS.md)
