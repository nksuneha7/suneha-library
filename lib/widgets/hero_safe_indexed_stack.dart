import 'package:flutter/widgets.dart';

class HeroSafeIndexedStack extends StatelessWidget {
  const HeroSafeIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: index,
      children: [
        for (var childIndex = 0; childIndex < children.length; childIndex++)
          HeroMode(
            enabled: childIndex == index,
            child: children[childIndex],
          ),
      ],
    );
  }
}
