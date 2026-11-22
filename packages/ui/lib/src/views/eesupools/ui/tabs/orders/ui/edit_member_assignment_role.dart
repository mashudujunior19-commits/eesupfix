import 'package:bootstrap_icons/bootstrap_icons.dart';
import 'package:data/eesupools/models/eesupool.dart';
import 'package:data/eesupools/models/eesupool_member.dart';
import 'package:data/eesupools/models/eesupool_order.dart';
import 'package:data/orders/models/order.dart';
import 'package:ui/src/core/extensions/bg_image_deco_ext.dart';
import 'package:ui/src/core/extensions/bottom_sheet_context_ext.dart';
import 'package:ui/src/core/extensions/context_alerts_ext.dart';
import 'package:ui/src/core/extensions/context_theme_ext.dart';
import 'package:ui/src/core/extensions/sizedbox_ext.dart';
import 'package:ui/src/views/eesupools/ui/tabs/members/ui/select_member_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_iconly/flutter_iconly.dart';

class EditOrderAssignmentsDialog extends StatefulWidget {
  const EditOrderAssignmentsDialog({
    super.key,
    required this.order,
    required this.pool,
  });
  final Order order;
  final EESUpool pool;

  @override
  State<EditOrderAssignmentsDialog> createState() =>
      _EditOrderAssignmentsDialogState();
}

class _EditOrderAssignmentsDialogState
    extends State<EditOrderAssignmentsDialog> {
  List<MemberOrderAssignment> assignments = [];

  /// Roles an admin can pick. Owner is implicit and None isn't a role.
  static const _assignableRoles = [
    OrderEditPrivilage.packer,
    OrderEditPrivilage.dispatcher,
    OrderEditPrivilage.all,
  ];

  /// Member ids (added in this dialog) that belong to the customer who
  /// placed the order: they may dispatch it but not pack it. The database
  /// enforces the same rule for assignments that were already saved.
  final Set<String> _customerMemberIds = {};

  bool _packs(OrderEditPrivilage? role) =>
      role == OrderEditPrivilage.packer || role == OrderEditPrivilage.all;

  @override
  void initState() {
    super.initState();
    setState(() {
      assignments = [...widget.order.assignments];
    });
  }

  void addAssignment(EESUpoolMember member) {
    bool alreadyExists =
        assignments.any((element) => element.memberId == member.memberId);

    if (member.isVerified == false) {
      context.snackBarError(
        '${member.fullName} is not verified and cannot be assigned a role.',
      );
      return;
    }

    final isCustomer = member.userId == widget.order.customerId;
    if (isCustomer) _customerMemberIds.add(member.memberId);

    if (!alreadyExists) {
      setState(() {
        assignments.add(
          MemberOrderAssignment(
            memberId: member.memberId,
            fullName: member.fullName,
            orderId: widget.order.id!,
            eesupoolOrderId: widget.order.eesupoolOrderId!,
            // Someone can't pack their own order, so the customer starts
            // out as its dispatcher instead.
            privilage: isCustomer
                ? OrderEditPrivilage.dispatcher
                : OrderEditPrivilage.all,
            corpName: null,
          ),
        );
      });
    }
  }

  void setRole(OrderEditPrivilage role, MemberOrderAssignment assignment) {
    if (_packs(role) && _customerMemberIds.contains(assignment.memberId)) {
      context.snackBarError('Members cannot pack their own orders.');
      return;
    }
    setState(() {
      assignment = assignment.copyWith(privilage: role);
    });

    assignments = assignments.map((e) {
      if (e.memberId == assignment.memberId) {
        return assignment;
      }
      return e;
    }).toList();
  }

  bool isValidAssignments(BuildContext cx) {
    if (assignments.any((a) => !_assignableRoles.contains(a.privilage))) {
      cx.snackBarError('Select a role for every member');
      return false;
    }

    int packerCounts = assignments
        .where((element) => element.privilage == OrderEditPrivilage.packer)
        .length;

    if (packerCounts > 1) {
      cx.snackBarError('Only one packer is allowed');
      return false;
    }

    int dispatcherCounts = assignments
        .where((element) => element.privilage == OrderEditPrivilage.dispatcher)
        .length;

    if (dispatcherCounts > 1) {
      cx.snackBarError('Only one dispatcher is allowed');
      return false;
    }

    final hasAll = assignments
        .where((element) => element.privilage == OrderEditPrivilage.all)
        .isNotEmpty;

    if (hasAll && packerCounts > 0) {
      cx.snackBarError(
          'If all is selected on one of the members, a packer is not allowed');
      return false;
    }

    if (hasAll && dispatcherCounts > 0) {
      cx.snackBarError(
          'If all is selected on one of the members, a dispatcher is not allowed');
      return false;
    }
    int allCount = assignments
        .where((element) => element.privilage == OrderEditPrivilage.all)
        .length;

    if (allCount > 1) {
      cx.snackBarError('Only one member can have all privilages');
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text('Edit Assignments'),
        actions: [
          IconButton(
            onPressed: () {
              context
                  .showBottomSheetDialog(
                      child: SelectMemberDialog(pool: widget.pool, forRole: true))
                  .then((value) {
                if (value != null) {
                  addAssignment(value as EESUpoolMember);
                }
              });
            },
            icon: const Icon(Icons.add),
          )
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(left: 20, right: 20),
        child: ElevatedButton(
          onPressed: () async {
            if (isValidAssignments(context)) {
              Navigator.of(context).pop(assignments);
            }
          },
          child: const Text('Save'),
        ),
      ),
      body: Container(
        decoration: context.bgImage,
        child: ListView.builder(
          itemCount: assignments.length,
          itemBuilder: (BuildContext context, int index) {
            final assignment = assignments[index];
            return Container(
              margin: const EdgeInsets.only(left: 10, right: 10, top: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: Colors.grey.shade200,
                    blurRadius: 5,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.only(left: 10, right: 10),
                leading: CircleAvatar(
                  backgroundColor: Colors.grey.shade200,
                  radius: 19,
                  child: const Icon(
                    BootstrapIcons.person,
                    color: Colors.grey,
                    size: 19,
                  ),
                ),
                title: Text(
                  assignment.fullName ?? 'Unknown',
                  style: context.textTheme.labelMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                subtitle: Row(
                  children: [
                    const Text('Role: '),
                    5.sW,
                    SizedBox(
                      height: 25,
                      width: 100,
                      child: DropdownButton<OrderEditPrivilage>(
                        // A role the picker doesn't offer (e.g. a legacy
                        // "None") shows the hint instead of crashing the
                        // dropdown.
                        value: _assignableRoles.contains(assignment.privilage)
                            ? assignment.privilage
                            : null,
                        hint: Text(
                          'Select role',
                          style: context.textTheme.labelSmall?.copyWith(
                            color: context.colorScheme.error,
                          ),
                        ),
                        isExpanded: true,
                        dropdownColor: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        underline: const SizedBox(),
                        icon: const Icon(IconlyLight.arrowDown2, size: 16),
                        onChanged: (OrderEditPrivilage? value) {
                          if (value == null) {
                            return;
                          }
                          switch (value) {
                            case OrderEditPrivilage.none:
                              setRole(value, assignment);
                              break;
                            case OrderEditPrivilage.packer:
                              setRole(value, assignment);
                              break;
                            case OrderEditPrivilage.dispatcher:
                              setRole(value, assignment);
                              break;
                            case OrderEditPrivilage.owner:
                              return;
                            case OrderEditPrivilage.all:
                              setRole(value, assignment);
                              break;
                          }
                        },
                        style: context.textTheme.labelMedium?.copyWith(
                          color: Colors.black,
                        ),
                        items: _assignableRoles
                            .map(
                              (e) => DropdownMenuItem(
                                value: e,
                                child: Text(
                                  e.label,
                                  style: context.textTheme.labelSmall
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
                trailing: InkWell(
                  onTap: () {
                    setState(() {
                      assignments.removeAt(index);
                    });
                  },
                  child: const Icon(IconlyLight.delete, size: 19),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
