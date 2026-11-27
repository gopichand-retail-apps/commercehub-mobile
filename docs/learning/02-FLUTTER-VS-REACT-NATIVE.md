# Flutter and React Native

| Concept | SupportFlow | React Native comparison |
| --- | --- | --- |
| UI description | Immutable widgets build the view. Elements retain identity and connect widgets to render objects. | React elements describe UI and reconciliation retains instances, with different ownership of native layout and rendering. |
| Layout | Constraints travel down the tree and sizes return to parents. `CenteredPage` bounds content and lets it scroll. | Flexbox and Yoga solve RN layouts. An unconstrained Flutter scroll child has a different failure mode. |
| Local state | Text controllers, focus nodes and `setState` support editing. Dispose resources in widget state. | Controlled inputs and hook cleanup are comparable but framework lifetimes differ. |
| State/DI | Riverpod providers expose dependencies, async values and disposal. | Context can pass dependencies. Redux and TanStack Query handle other pieces; there is no direct one-to-one mapping. |
| Native calls | Secure storage implements a typed Dart interface behind a platform package. | A native module can expose keychain access, with different tools and process boundaries. |

Open [Workspace](../../mobile/lib/features/cases/workspace.dart) and [shared widgets](../../mobile/lib/shared/widgets.dart). In DevTools Inspector, inspect the 380 dp tablet inbox constraint and compare it with a compact screen. Predict what changes at 200% text scale before running the widget test. [Flutter adaptive UI](https://docs.flutter.dev/ui/adaptive-responsive)
