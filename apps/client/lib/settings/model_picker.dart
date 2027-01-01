import 'package:flutter/material.dart';

/// Keep filtering local. Searching never sends a second request to the server.
class ModelPicker extends StatefulWidget {
  const ModelPicker({super.key, required this.models, required this.selected});
  final List<String> models;
  final String selected;

  @override
  State<ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<ModelPicker> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final matches = widget.models
        .where((id) => id.toLowerCase().contains(query))
        .toList();
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: SizedBox(
        width: 480,
        height: 490,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: '搜索模型（${widget.models.length}）',
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onChanged: (v) =>
                          setState(() => query = v.trim().toLowerCase()),
                      onSubmitted: (_) {
                        if (matches.length == 1) {
                          Navigator.pop(context, matches.single);
                        }
                      },
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
            ),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('没有匹配的模型'))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final id = matches[i];
                        return ListTile(
                          title: Text(id),
                          selected: id == widget.selected,
                          trailing: id == widget.selected
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => Navigator.pop(context, id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
