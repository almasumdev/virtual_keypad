import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'standalone_input_control.dart';
import 'standalone_scope.dart';

/// Shares Flutter's single text input control between every standalone keypad.
///
/// `TextInput.setInputControl` holds one control for the whole application, so
/// keypads that each installed their own took it from one another. This is the
/// only control installed, and it passes each field to one keypad: the closest
/// one in the widget tree, or the newest when several are equally close.
class StandaloneInputRouter with TextInputControl {
  StandaloneInputRouter._();

  /// The router every standalone keypad registers with.
  static final StandaloneInputRouter instance = StandaloneInputRouter._();

  // In the order they were built. The context is null while a keypad is out of
  // the tree, when looking up its ancestors is not allowed.
  final Map<StandaloneInputControl, BuildContext?> _keypads = {};
  StandaloneInputControl? _active;
  TextInputClient? _client;
  TextInputConfiguration? _configuration;
  bool _shown = false;

  /// Adds a keypad, taking over text input when it is the first one.
  void register(StandaloneInputControl control, BuildContext context) {
    _keypads[control] = context;
    if (_keypads.length == 1) TextInput.setInputControl(this);
    _scheduleReroute();
  }

  /// Removes a keypad, handing text input back when it was the last one.
  void unregister(StandaloneInputControl control) {
    if (!_keypads.containsKey(control)) return;
    _keypads.remove(control);
    if (identical(_active, control)) _active = null;
    if (_keypads.isNotEmpty) {
      _scheduleReroute();
      return;
    }
    _client = null;
    _configuration = null;
    _shown = false;
    TextInput.restorePlatformInputControl();
  }

  /// Sets a keypad aside while it is out of the tree.
  ///
  /// It is either about to be disposed or being moved by a [GlobalKey], so it
  /// keeps its place and the platform keyboard stays away.
  void deactivate(StandaloneInputControl control) {
    if (_keypads.containsKey(control)) _keypads[control] = null;
  }

  /// Brings back a keypad that was moved rather than disposed.
  void activate(StandaloneInputControl control, BuildContext context) {
    if (!_keypads.containsKey(control)) return;
    _keypads[control] = context;
    _scheduleReroute();
  }

  // Keypads come and go while the tree is building or locked, and a route
  // change calls setState on the keypads involved, so it waits for the frame.
  void _scheduleReroute() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _reroute());
  }

  void _reroute() {
    if (_keypads.isEmpty || !_shown) return;
    if (_client == null) {
      // The field was focused before the first keypad was built.
      final field = FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>();
      if (field == null) return;
      _client = field;
      _configuration = field.textInputConfiguration;
    }
    if (_pick() == _active) return;
    attach(_client!, _configuration!);
    show();
  }

  StandaloneInputControl? _pick() {
    final field = FocusManager.instance.primaryFocus?.context;
    if (field == null || !field.mounted) return _active ?? _keypads.keys.last;

    final scope = VirtualKeypadStandaloneScope.maybeOf(field);
    final distances = <Element, int>{};
    field.visitAncestorElements((ancestor) {
      distances[ancestor] = distances.length;
      return true;
    });

    StandaloneInputControl? closest;
    var closestDistance = distances.length;
    _keypads.forEach((control, context) {
      if (context == null) return;
      final keypadScope = VirtualKeypadStandaloneScope.maybeOf(context);
      if (keypadScope != null && keypadScope != scope) return;
      var distance = distances.length;
      context.visitAncestorElements((ancestor) {
        distance = distances[ancestor] ?? distance;
        return !distances.containsKey(ancestor);
      });
      if (distance <= closestDistance) {
        closest = control;
        closestDistance = distance;
      }
    });
    return closest;
  }

  @override
  void attach(TextInputClient client, TextInputConfiguration configuration) {
    _client = client;
    _configuration = configuration;
    final next = _pick();
    if (next != _active) {
      _active?.detach(client);
      _active?.hide();
      _active = next;
    }
    _active?.attach(client, configuration);
  }

  @override
  void detach(TextInputClient client) {
    _client = null;
    _configuration = null;
    _active?.detach(client);
  }

  @override
  void updateConfig(TextInputConfiguration configuration) {
    _configuration = configuration;
    _active?.updateConfig(configuration);
  }

  @override
  void setEditingState(TextEditingValue value) =>
      _active?.setEditingState(value);

  @override
  void show() {
    _shown = true;
    // Showing looks up the keypad's scope, which it cannot do out of the tree.
    if (_keypads[_active] != null) _active?.show();
  }

  @override
  void hide() {
    _shown = false;
    _active?.hide();
  }
}
