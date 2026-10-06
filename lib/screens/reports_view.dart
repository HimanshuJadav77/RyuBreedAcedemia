import 'package:flutter/material.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'pricing_tier_modal.dart';

class ReportsView extends StatefulWidget {
  final AppState state;

  const ReportsView({super.key, required this.state});

  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView> {
  int _activeSubTab = 0; // 0: Notices & Updates, 1: Performance & Attendance, 2: Document Generators

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final isDark = state.isDarkMode;

    return Column(
      children: [
        // Sub-navigation bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Row(
              children: [
                _buildSubTabItem('Notices', 0, isDark),
                _buildSubTabItem('Analytics', 1, isDark),
                _buildSubTabItem('Documents', 2, isDark),
              ],
            ),
          ),
        ),

        // Sub-Tab Content
        Expanded(
          child: IndexedStack(
            index: _activeSubTab,
            children: [
              _buildNoticesTab(isDark),
              _buildAnalyticsTab(isDark),
              _buildDocumentsTab(isDark),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSubTabItem(String label, int index, bool isDark) {
    final isSelected = _activeSubTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _activeSubTab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppColors.darkSurfaceElevated : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: isSelected
                ? Border.all(color: AppColors.accent, width: 1.2)
                : null,
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.1),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected
                    ? AppColors.accent
                    : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 1. Notices & Announcements
  Widget _buildNoticesTab(bool isDark) {
    final notices = widget.state.notices;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Institute Broadcasts',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
                ),
                Text(
                  'Push updates to students & parents',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                  ),
                ),
              ],
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('New Notice', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
              onPressed: () => _showCreateNoticeModal(context),
            ),
          ],
        ),

        const SizedBox(height: 14),

        ...notices.map((n) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: n.isUrgent
                    ? const Color(0xFFEF4444).withValues(alpha: 0.3)
                    : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (n.isUrgent ? const Color(0xFFEF4444) : AppColors.accent).withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    n.isUrgent ? Icons.campaign_rounded : Icons.notifications_rounded,
                    color: n.isUrgent ? const Color(0xFFEF4444) : AppColors.accent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              n.title,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                              ),
                            ),
                          ),
                          Text(
                            n.date,
                            style: TextStyle(
                              fontSize: 10,
                              color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        n.message,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkSurfaceHover : AppColors.lightSurfaceHover,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Target: ${n.target}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // 2. Attendance & Fee Reports
  Widget _buildAnalyticsTab(bool isDark) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      children: [
        Text(
          'Institute Performance & Analytics',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
        Text(
          'Attendance trends, fee collection status & student health',
          style: TextStyle(
            fontSize: 11,
            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
          ),
        ),

        const SizedBox(height: 14),

        // Summary Statistics Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.pie_chart_rounded, color: AppColors.accent, size: 20),
                  SizedBox(width: 8),
                  Text('Monthly Fee Collection Status', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _buildReportMetric('₹3,45,000', 'Total Collected', const Color(0xFF10B981), isDark),
                  ),
                  Expanded(
                    child: _buildReportMetric('₹42,500', 'Pending Dues', const Color(0xFFEF4444), isDark),
                  ),
                  Expanded(
                    child: _buildReportMetric('89.0%', 'Collection Rate', AppColors.accent, isDark),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: const LinearProgressIndicator(
                  value: 0.89,
                  backgroundColor: Color(0xFFFEE2E2),
                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF10B981)),
                  minHeight: 8,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Attendance Trends Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.trending_up_rounded, color: AppColors.accent, size: 20),
                  SizedBox(width: 8),
                  Text('Batch Attendance Overview', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 12),
              _buildBatchAttnRow('NEET Physics Elite', '96.5%', const Color(0xFF10B981)),
              _buildBatchAttnRow('JEE Advanced Maths', '91.0%', const Color(0xFF10B981)),
              _buildBatchAttnRow('Class 10 Foundation Alpha', '82.5%', const Color(0xFFF59E0B)),
              _buildBatchAttnRow('Biotech Crash Batch', '74.0%', const Color(0xFFEF4444)),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Export Report Button
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            icon: const Icon(Icons.file_download_rounded, size: 18),
            label: const Text('Export Monthly Institute Report (PDF)', style: TextStyle(fontWeight: FontWeight.w700)),
            onPressed: () {
              if (!widget.state.hasSmartLicense) {
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (c) => PricingTierModal(state: widget.state),
                );
                return;
              }
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Monthly Performance PDF exported successfully!')),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildReportMetric(String val, String label, Color color, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildBatchAttnRow(String batch, String pct, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(batch, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          Text(pct, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }

  // 3. Document Generators
  Widget _buildDocumentsTab(bool isDark) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
      children: [
        Text(
          'Document & Certificate Generator',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
          ),
        ),
        Text(
          'Generate professional print-ready ID cards, certificates and mark-sheets',
          style: TextStyle(
            fontSize: 11,
            color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted,
          ),
        ),

        const SizedBox(height: 14),

        _buildDocCard(
          title: 'Student ID Card with QR',
          sub: 'Generate scannable PVC student ID cards with roll number and batch info',
          icon: Icons.badge_rounded,
          onTap: () => _showIdCardPreview(context, isDark),
          isDark: isDark,
        ),

        _buildDocCard(
          title: 'Academic Merit Certificate',
          sub: 'Custom logo, signatures, rank badges & instant PDF export',
          icon: Icons.workspace_premium_rounded,
          onTap: () => _showCertificatePreview(context, isDark),
          isDark: isDark,
        ),

        _buildDocCard(
          title: 'Official Tuition Fee Receipt',
          sub: 'Generate itemized fee clearance receipt for parents',
          icon: Icons.receipt_long_rounded,
          onTap: () {
            if (!widget.state.hasSmartLicense) {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (c) => PricingTierModal(state: widget.state),
              );
              return;
            }
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Fee Receipt Template ready for export!')),
            );
          },
          isDark: isDark,
        ),
      ],
    );
  }

  Widget _buildDocCard({
    required String title,
    required String sub,
    required IconData icon,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.accentLight,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: AppColors.accent, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(fontSize: 11, color: isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted)),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: onTap,
            child: const Text('Open', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _showIdCardPreview(BuildContext context, bool isDark) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurfaceElevated : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4))),
              const SizedBox(height: 16),
              Container(
                width: 280,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.accent, width: 2),
                  boxShadow: [
                    BoxShadow(color: AppColors.accent.withValues(alpha: 0.15), blurRadius: 16, offset: const Offset(0, 4)),
                  ],
                ),
                child: Column(
                  children: [
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('RYUBREED ACADEMIA', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: AppColors.accent, letterSpacing: 1.0)),
                        Text('STUDENT ID', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: Colors.grey)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: AppColors.accentLight,
                      child: const Text('👨🎓', style: TextStyle(fontSize: 28)),
                    ),
                    const SizedBox(height: 8),
                    const Text('AARAV SHARMA', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.black)),
                    const Text('ID: STU-101 • Roll: 24P-01', style: TextStyle(fontSize: 11, color: AppColors.accent, fontWeight: FontWeight.w700)),
                    const Text('NEET Physics Elite Batch', style: TextStyle(fontSize: 10, color: Colors.grey)),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(8)),
                      child: const Icon(Icons.qr_code_2_rounded, size: 50, color: Colors.black),
                    ),
                    const SizedBox(height: 6),
                    const Text('VALID TILL: MARCH 2027', style: TextStyle(fontSize: 8, color: Colors.grey, letterSpacing: 0.8)),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 18),
                  label: const Text('Export Print-Ready PDF', style: TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: () {
                    if (!widget.state.hasSmartLicense) {
                      Navigator.pop(ctx);
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (c) => PricingTierModal(state: widget.state),
                      );
                      return;
                    }
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ID Card PDF downloaded!')));
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showCertificatePreview(BuildContext context, bool isDark) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurfaceElevated : Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(4))),
              const SizedBox(height: 16),
              const Icon(Icons.workspace_premium_rounded, size: 40, color: Colors.amber),
              const SizedBox(height: 6),
              const Text('Certificate of Academic Merit', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              const Text('Presented by RyuBreed Academia', style: TextStyle(fontSize: 12, color: AppColors.accent, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                ),
                child: const Text(
                  'This is proudly presented to Aarav Sharma for securing Rank #1 with 98% in Thermodynamics Sprint 2026.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, height: 1.4, fontStyle: FontStyle.italic),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Download High-Res Certificate', style: TextStyle(fontWeight: FontWeight.w700)),
                  onPressed: () {
                    if (!widget.state.hasSmartLicense) {
                      Navigator.pop(ctx);
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (c) => PricingTierModal(state: widget.state),
                      );
                      return;
                    }
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Certificate downloaded!')));
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showCreateNoticeModal(BuildContext context) {
    final isDark = widget.state.isDarkMode;
    final titleCtrl = TextEditingController();
    final messageCtrl = TextEditingController();
    bool isUrgent = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurfaceElevated : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40, height: 4,
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Post New Notice',
                    style: TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800,
                      color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: 'Title *',
                      hintText: 'e.g. Holiday Announcement',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: messageCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: 'Message *',
                      hintText: 'Enter notice details...',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Checkbox(
                        value: isUrgent,
                        activeColor: AppColors.accent,
                        onChanged: (v) => setModalState(() => isUrgent = v ?? false),
                      ),
                      const Text('Mark as Urgent', style: TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text('Post Notice', style: TextStyle(fontWeight: FontWeight.w800)),
                      onPressed: () {
                        final title = titleCtrl.text.trim();
                        final message = messageCtrl.text.trim();
                        if (title.isEmpty || message.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Please enter Title and Message.')),
                          );
                          return;
                        }
                        widget.state.addNoticeLocally(NoticeModel(
                          id: 'N-${DateTime.now().millisecondsSinceEpoch}',
                          title: title,
                          message: message,
                          date: 'Today',
                          target: 'All Students',
                          isUrgent: isUrgent,
                        ));
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Notice "$title" posted!'),
                            backgroundColor: const Color(0xFF10B981),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
