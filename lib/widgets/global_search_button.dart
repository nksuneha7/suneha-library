import 'package:flutter/material.dart';

import '../screens/student_search_screen.dart';

class GlobalSearchButton extends StatelessWidget {
  const GlobalSearchButton({
    super.key,
    this.margin,
  });

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;

    final isSmallPhone = width < 360;
    final isDesktop = width >= 900;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 760 : 680,
        ),
        child: Container(
          margin: margin ??
              EdgeInsets.fromLTRB(
                isSmallPhone ? 12 : 18,
                10,
                isSmallPhone ? 12 : 18,
                14,
              ),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const StudentSearchScreen(),
                  ),
                );
              },
              child: Container(
                height: isSmallPhone ? 52 : 58,
                padding: EdgeInsets.symmetric(
                  horizontal: isSmallPhone ? 13 : 16,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: const Color(0xFFE7E8F0),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0D101828),
                      blurRadius: 18,
                      offset: Offset(0, 7),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: isSmallPhone ? 24 : 27,
                      color: const Color(0xFF5B4FE9),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        isSmallPhone
                            ? 'Search student...'
                            : 'Search student, ID, phone, seat or room',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isSmallPhone ? 13 : 14.5,
                          color: const Color(0xFF8B92A7),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF2F0FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: Color(0xFF5B4FE9),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
