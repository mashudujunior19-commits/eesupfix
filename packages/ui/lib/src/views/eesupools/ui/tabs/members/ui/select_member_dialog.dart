import 'package:data/eesupools/models/eesupool.dart';
import 'package:data/eesupools/repository/eesupool_orders_repo.dart';
import 'package:data/eesupools/repository/eesupool_repo.dart';
import 'package:ui/src/core/extensions/slide_in_animation_ext.dart';
import 'package:ui/src/core/widgets/fullscreen_error_widget.dart';
import 'package:ui/src/core/widgets/fullscreen_loading_shimmer.dart';
import 'package:ui/src/views/eesupools/ui/tabs/members/bloc/members_bloc.dart';
import 'package:ui/src/views/eesupools/ui/tabs/members/ui/member_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:data/utils/eesup_exception.dart';

/// Lists a pool's members so one can be picked. With [forRole] true the
/// picker is for giving a KasiPool role, so corporates that are not Kasi Lift
/// organisations are left out (the database refuses them as well).
class SelectMemberDialog extends StatefulWidget {
  const SelectMemberDialog({super.key, required this.pool, this.forRole = false});
  final EESUpool pool;
  final bool forRole;

  @override
  State<SelectMemberDialog> createState() => _SelectMemberDialogState();
}

class _SelectMemberDialogState extends State<SelectMemberDialog> {
  Set<String> _barred = {};

  EESUpool get pool => widget.pool;

  @override
  void initState() {
    super.initState();
    if (widget.forRole && pool.eesupoolId != null) {
      context
          .read<EESUpoolRepository>()
          .roleIneligibleMemberIds(pool.eesupoolId!)
          .then((ids) {
        if (mounted) setState(() => _barred = ids);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('Select member'),
      ),
      body: BlocProvider(
        create: (context) => MembersBloc(context.read<EESUpoolRepository>())
          ..add(MembersFetched(pool.eesupoolId!, 50)),
        child: BlocBuilder<MembersBloc, MembersState>(
          builder: (context, state) {
            if (state is MembersLoading) {
              return const FullScreenLoadingShimmer();
            } else if (state is MembersLoaded) {
              final members = state.members
                  .where((m) => !_barred.contains(m.memberId))
                  .toList();
              return ListView.builder(
                itemCount: members.length,
                itemBuilder: (context, index) {
                  return MemberCard(
                    member: members[index],
                    pool: pool,
                    onTap: () {
                      Navigator.of(context).pop(members[index]);
                    },
                  ).animate().slideIn((50 * index).toDouble());
                },
              );
            } else {
              return FullScreenError(
                exception: EESUpException(
                  message: "Something went wrong while getting the members",
                ),
              );
            }
          },
        ),
      ),
    );
  }
}
