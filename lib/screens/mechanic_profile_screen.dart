import 'package:flutter/material.dart';

class MechanicInspectionSummary {
  const MechanicInspectionSummary({
    required this.plate,
    required this.vehicle,
    required this.status,
    required this.date,
    required this.defectsCount,
  });

  final String plate;
  final String vehicle;
  final String status;
  final DateTime? date;
  final int defectsCount;
}

class MechanicProfileScreen extends StatelessWidget {
  const MechanicProfileScreen({
    super.key,
    required this.inspections,
    required this.inspectionsThisMonth,
  });

  final List<MechanicInspectionSummary> inspections;
  final int inspectionsThisMonth;

  int get _withFindings =>
      inspections.where((inspection) => inspection.defectsCount > 0).length;

  int get _withoutFindings => inspections.length - _withFindings;

  String _formatDate(DateTime? date) {
    if (date == null) return 'Fecha no disponible';
    final localDate = date.toLocal();
    final day = localDate.day.toString().padLeft(2, '0');
    final month = localDate.month.toString().padLeft(2, '0');
    return '$day/$month/${localDate.year}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final recentInspections = inspections.take(4).toList(growable: false);

    return Scaffold(
      appBar: AppBar(title: const Text('Cuenta de mecánico')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          _ProfileHeader(colors: colors),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  'Tu actividad',
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                _monthName(DateTime.now().month),
                style: textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.48,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _ActivityCard(
                title: 'Revisiones este mes',
                value: '$inspectionsThisMonth',
                icon: Icons.calendar_month_rounded,
                accent: const Color(0xFFFFB800),
                background: colors.surfaceContainerLow,
                description: 'informes completados',
              ),
              _ActivityCard(
                title: 'Total realizadas',
                value: '${inspections.length}',
                icon: Icons.fact_check_outlined,
                accent: colors.primary,
                background: colors.surfaceContainerLow,
                description: 'en este dispositivo',
              ),
              _ActivityCard(
                title: 'Sin hallazgos',
                value: '$_withoutFindings',
                icon: Icons.verified_outlined,
                accent: Colors.green.shade700,
                background: colors.surfaceContainerLow,
                description: 'vehículos en buen estado',
              ),
              _ActivityCard(
                title: 'Con hallazgos',
                value: '$_withFindings',
                icon: Icons.build_circle_outlined,
                accent: Colors.deepOrange.shade700,
                background: colors.surfaceContainerLow,
                description: 'requieren seguimiento',
              ),
            ],
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Perfil profesional',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                const _ProfileDetail(
                  icon: Icons.badge_outlined,
                  label: 'Rol',
                  value: 'Mecánico inspector',
                ),
                const Divider(height: 24),
                const _ProfileDetail(
                  icon: Icons.home_repair_service_outlined,
                  label: 'Área de trabajo',
                  value: 'Inspección y diagnóstico de vehículos',
                ),
                const Divider(height: 24),
                const _ProfileDetail(
                  icon: Icons.phone_android_outlined,
                  label: 'Tipo de cuenta',
                  value: 'Perfil local de este dispositivo',
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Últimas revisiones',
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '${inspections.length} total',
                style: textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (recentInspections.isEmpty)
            _EmptyActivityCard(colors: colors)
          else
            ...recentInspections.map(
              (inspection) => _RecentInspectionTile(
                inspection: inspection,
                dateLabel: _formatDate(inspection.date),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'Las estadísticas se calculan con los informes guardados en este móvil. '
            'Las revisiones de demostración no se incluyen.',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  String _monthName(int month) {
    const names = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];
    return names[month - 1].toUpperCase();
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF111C32), Color(0xFF25395B)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.2),
            blurRadius: 18,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: const Color(0xFFFFB800),
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Icon(
              Icons.engineering_rounded,
              color: Color(0xFF111C32),
              size: 38,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mecánico inspector',
                  style: textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Rodi Vision · cuenta local',
                  style: textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Text(
                    'PERFIL PROFESIONAL',
                    style: textTheme.labelSmall?.copyWith(
                      color: const Color(0xFFFFD56A),
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.accent,
    required this.background,
    required this.description,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color accent;
  final Color background;
  final String description;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 19, color: accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            value,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w900,
              height: 1,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            description,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileDetail extends StatelessWidget {
  const _ProfileDetail({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: colors.primary, size: 21),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RecentInspectionTile extends StatelessWidget {
  const _RecentInspectionTile({
    required this.inspection,
    required this.dateLabel,
  });

  final MechanicInspectionSummary inspection;
  final String dateLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasFindings = inspection.defectsCount > 0;
    final statusColor = hasFindings ? Colors.deepOrange : Colors.green;

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: statusColor.withValues(alpha: 0.12),
            foregroundColor: statusColor,
            child: Icon(
              hasFindings ? Icons.build_outlined : Icons.check_rounded,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  inspection.plate,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                Text(
                  inspection.vehicle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(dateLabel, style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(height: 3),
              Text(
                hasFindings ? '${inspection.defectsCount} hallazgos' : 'Óptimo',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyActivityCard extends StatelessWidget {
  const _EmptyActivityCard({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.assignment_outlined,
            size: 34,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: 9),
          Text(
            'Aún no hay revisiones completadas',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Tus próximos informes aparecerán aquí.',
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
