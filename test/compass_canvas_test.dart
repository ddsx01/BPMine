import 'package:bpmine/ui/compass/compass_canvas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CompassCanvasController.nearestPlane selects closest cardinal screen', () {
    expect(CompassCanvasController.nearestPlane(const Offset(0.1, -0.1)), CompassPlane.center);
    expect(CompassCanvasController.nearestPlane(const Offset(0.8, 0.1)), CompassPlane.east);
    expect(CompassCanvasController.nearestPlane(const Offset(-0.9, 0.0)), CompassPlane.west);
    expect(CompassCanvasController.nearestPlane(const Offset(0.0, -0.8)), CompassPlane.north);
    expect(CompassCanvasController.nearestPlane(const Offset(0.0, 0.9)), CompassPlane.south);
  });

  testWidgets('CompassCanvas renders center plane and switches on goToPlane', (tester) async {
    final ctrl = CompassCanvasController();
    await tester.pumpWidget(
      MaterialApp(
        home: CompassCanvas(
          controller: ctrl,
          backgroundColor: Colors.black,
          center: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () => ctx.goToPlane(CompassPlane.east),
                child: const Text('CENTER_VIEW'),
              ),
            ),
          ),
          north: const Text('NORTH_VIEW'),
          west: const Text('WEST_VIEW'),
          east: const Text('EAST_VIEW'),
          south: const Text('SOUTH_VIEW'),
        ),
      ),
    );

    expect(find.text('CENTER_VIEW'), findsOneWidget);
    await tester.tap(find.text('CENTER_VIEW'));
    await tester.pumpAndSettle();
    expect(find.text('EAST_VIEW'), findsOneWidget);
  });

  testWidgets('CompassCanvas keeps full size during mid-swipe pan (no black screen)', (tester) async {
    final ctrl = CompassCanvasController();
    await tester.pumpWidget(
      MaterialApp(
        home: CompassCanvas(
          controller: ctrl,
          backgroundColor: Colors.black,
          center: const Center(child: Text('CENTER_VIEW')),
          north: const Center(child: Text('NORTH_VIEW')),
          west: const Center(child: Text('WEST_VIEW')),
          east: const Center(child: Text('EAST_VIEW')),
          south: const Center(child: Text('SOUTH_VIEW')),
        ),
      ),
    );

    final gesture = await tester.startGesture(const Offset(400, 300));
    await gesture.moveBy(const Offset(-200, 0));
    await tester.pump();

    // West is now > 1.05 screens away, but Stack must remain full 800x600 viewport.
    final stackSize = tester.getSize(find.byType(Stack).first);
    expect(stackSize, const Size(800, 600));
    expect(find.text('CENTER_VIEW'), findsOneWidget);
    expect(find.text('EAST_VIEW'), findsOneWidget);

    await gesture.moveBy(const Offset(-300, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(ctrl.current, CompassPlane.east);
  });
}
