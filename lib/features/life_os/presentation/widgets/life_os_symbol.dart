import 'package:flutter/material.dart';

/// The identity of each symbol of the capture syntax: the only place where its
/// color, icon, name and meaning are written. The keys above the keyboard, the chips
/// while writing, the vitrine, the blocks and the search all read it from here.
enum LifeOsSymbol {
  link('@', 'Collegamento', Icons.alternate_email_rounded, Color(0xFF818CF8),
      does: 'Mette dentro a un\'altra entità, se scritto in testa. Nel testo collega soltanto, '
          'come @~Nome. @!Nome dice che ti blocca.',
      example: '@Solducci'),
  collection('<', 'Collezione', Icons.folder_special_rounded, Color(0xFF22D3EE),
      does: 'Cataloga in una collezione. Se il nome è nuovo la crea, e la chip dice "Nuova". '
          'Si scrive in testa.',
      example: '<Moduli'),
  property('#', 'Proprietà', Icons.tag_rounded, Color(0xFFA3E635),
      does: 'Stato, priorità, proprietà con un valore. Ogni altra parola è un\'etichetta.',
      example: '#InCorso #Urgente #Budget:200'),
  nature('!', 'Natura', Icons.category_rounded, Color(0xFFEC4899),
      does: 'Dice che cos\'è: idea, progetto, pratica, concetto, entità o collezione. '
          'Si scrive in testa.',
      example: '!progetto'),
  posture('~', 'Postura', Icons.explore_outlined, Color(0xFFE879F9),
      does: 'Dice come la affronti: esplorazione, esecuzione, pratica o riflessione. '
          'Si scrive in testa.',
      example: '~esecuzione'),
  question('?', 'Domanda', Icons.help_outline_rounded, Color(0xFFF59E0B),
      does: 'Una domanda aperta, a inizio riga.', example: '?Quando partiamo'),
  decision('=', 'Decisione', Icons.gavel_rounded, Color(0xFF8B5CF6),
      does: 'Una decisione presa, a inizio riga. Rientrato sotto, il perché.',
      example: '=Andiamo in traghetto'),
  task('[ ]', 'Task', Icons.check_box_outlined, Color(0xFF10B981),
      does: 'Una cosa da fare, a inizio riga. Con [x] è già fatta.', example: '[ ] Prenotare ^ven'),
  date('^', 'Data', Icons.event_rounded, Color(0xFFF87171),
      does: 'Una scadenza: del seme se sta in testa o nel titolo, del task se sta nella sua riga. '
          'Anche ^ven, ^+3g, ^15/01, ^2027-01.',
      example: '^domani'),
  source('"', 'Fonte', Icons.format_quote_rounded, Color(0xFF3B82F6),
      does: 'Un libro, una frase, un riferimento, a inizio riga. Un link da solo è già una fonte.',
      example: '"Il viaggiatore incantato"'),
  expense(r'$', 'Spesa', Icons.payments_outlined, Color(0xFFFDE047),
      does: 'Un importo, a inizio riga. Per ora resta una nota: non crea una spesa.',
      example: r'$20 cena'),
  progress('%', 'Avanzamento', Icons.percent_rounded, Color(0xFF94A3B8),
      does: 'A che punto è, da 0 a 100. Si scrive in testa.', example: '%40');

  final String glyph;
  final String label;
  final IconData icon;
  final Color color;

  /// What writing it does, for the keys and the guide.
  final String does;
  final String example;

  const LifeOsSymbol(
    this.glyph,
    this.label,
    this.icon,
    this.color, {
    required this.does,
    required this.example,
  });

  /// The symbol written as [glyph]; `[x]` is a task too.
  static LifeOsSymbol of(String glyph) => glyph == '[x]'
      ? task
      : values.firstWhere(
          (s) => s.glyph == glyph,
          orElse: () => throw ArgumentError.value(glyph, 'glyph', 'not a symbol'),
        );

  static const _surface = Color(0xFF18181B);

  /// The neon look of the symbol. [strong] while pressed.
  BoxDecoration neon({double radius = 10, bool strong = false}) => BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: strong ? 0.38 : 0.14), _surface),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: color.withValues(alpha: strong ? 1 : 0.65)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: strong ? 0.65 : 0.35),
            blurRadius: strong ? 12 : 7,
          ),
        ],
      );
}

/// Something written with a symbol: the symbol in its color, then the text.
class SymbolChip extends StatelessWidget {
  final LifeOsSymbol symbol;

  /// The symbol as written, when it is not just [LifeOsSymbol.glyph] (`@~`, `[x]`).
  final String? glyph;
  final String text;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double fontSize;
  final EdgeInsets padding;

  const SymbolChip({
    super.key,
    required this.symbol,
    required this.text,
    this.glyph,
    this.leading,
    this.trailing,
    this.onTap,
    this.fontSize = 11.5,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: padding,
        decoration: symbol.neon(radius: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 4)],
            Flexible(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: glyph ?? symbol.glyph,
                    style: TextStyle(color: symbol.color, fontWeight: FontWeight.bold),
                  ),
                  TextSpan(text: text),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white, fontSize: fontSize),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 4), trailing!],
          ],
        ),
      ),
    );
  }
}

/// The symbol alone, to mark an item of its kind.
class SymbolBadge extends StatelessWidget {
  final LifeOsSymbol symbol;
  final String? glyph;

  const SymbolBadge(this.symbol, {super.key, this.glyph});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: symbol.neon(radius: 7),
      child: Text(
        glyph ?? symbol.glyph,
        textAlign: TextAlign.center,
        softWrap: false,
        style: TextStyle(color: symbol.color, fontSize: 12, height: 1.25, fontWeight: FontWeight.bold),
      ),
    );
  }
}
