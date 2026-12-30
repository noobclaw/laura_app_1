package com.lauraco.panlio

data class GroceryRow(val name:String,val dimension:String,val amount:Rational?,val lines:List<Ingredient>,val estimated:Boolean,
                      val custom:CustomGroceryItem? = null) {
    val id get() = custom?.let { "custom|"+it.id } ?: (name+"|"+dimension)
    val aisle get() = custom?.aisle ?: Data.index[name]?.aisle ?: "other"
    val signature get() = id+"|"+lines.map { it.source+it.raw+it.signatureQuantity+it.factor }.sorted().joinToString(";")
    val label get() = formatted("en")
    fun formatted(language: String): String {
        if (amount == null) return lines.joinToString(" · ") { it.quantity(language) }
        val units = lines.map { it.unit }.toSet()
        val unit = if (units == setOf("medium")) "medium" else dimension
        val text = CulinaryUnitFormatter.format(amount,unit,units,lines.first().metric,language)
        val pack = lines.map { it.pack }.distinct().singleOrNull().orEmpty()
        return if (pack.isEmpty()) text else "$text × $pack"
    }
}

fun Ingredient.quantity(language: String): String {
    val value = low ?: return raw
    val range = high?.let { CulinaryUnitFormatter.number(value)+"–"+CulinaryUnitFormatter.number(it) }
    val text = CulinaryUnitFormatter.measure(value, unit, language, range)
    return if (pack.isEmpty()) text else "$text × $pack"
}

object CulinaryUnitFormatter {
    fun number(value: Rational): String {
        val parts = value.toString().split(" ")
        val glyph = Data.catalog.fractions.entries.firstOrNull { it.value == parts.last() }?.key
        return if (glyph == null) value.display else (parts.dropLast(1)+glyph).joinToString(" ")
    }

    fun measure(value: Rational, unit: String, language: String, display: String? = null): String {
        val names = Data.catalog.unitNames[language] ?: Data.catalog.unitNames.getValue("en")
        val forms = (names[unit] ?: unit).split("/")
        val noun = if (value <= Rational(1) && display == null) forms.first() else forms.last()
        val quantity = display ?: number(value)
        return if (language == "ja" && unit in listOf("tsp","tbsp")) noun+quantity else "$quantity $noun"
    }

    fun format(amount: Rational, dimension: String, units: Set<String> = emptySet(),
               metric: Boolean = false, language: String = "en"): String {
        fun decimal(value: Rational, unit: String): String {
            val digits = String.format(java.util.Locale.forLanguageTag(language),"%.3f",value.value)
                .trimEnd('0').trimEnd('.',',')
            return measure(value,unit,language,digits)
        }
        if (dimension == "g") {
            if (!metric && units.any { it == "lb" || it == "oz" }) {
                val ounces = amount / Rational(226796185,8000000)
                return if (ounces >= Rational(16)) measure(ounces/Rational(16),"lb",language)
                    else measure(ounces,"oz",language)
            }
            return if (amount >= Rational(1000)) decimal(amount/Rational(1000),"kg") else decimal(amount,"g")
        }
        if (dimension != "ml") return measure(amount,dimension,language)
        if (metric && amount >= Rational(1000)) return decimal(amount/Rational(1000),"l")
        if (metric && (units.isEmpty() || units.any { it !in listOf("cup","tsp","tbsp") })) return decimal(amount,"ml")
        if (units == setOf("cup")) {
            val cup = if (metric) Rational(250) else Rational(59147,250)
            return measure(amount/cup,"cup",language)
        }
        val spoons = amount / Rational(59147,12000)
        return when {
            spoons >= Rational(48) -> measure(spoons/Rational(48),"cup",language)
            spoons >= Rational(3) -> measure(spoons/Rational(3),"tbsp",language)
            else -> measure(spoons,"tsp",language)
        }
    }
}

object GroceryMergeEngine {
    fun rebuild(lines:List<Ingredient>,estimates:Set<String> = emptySet()) =
        lines.groupBy { it.name }.flatMap { (name,group) ->
            val density=Data.index[name]?.densityGramsPerUsCup
            val allow=name in estimates && density!=null && group.map { it.dimension }.containsAll(listOf("g","ml"))
            group.groupBy { if(it.amount==null) "raw" else if(allow && it.dimension=="ml") "g" else it.dimension }.map { (dim,parts) ->
                val estimated=allow && dim=="g"
                val q=parts.fold(Rational.zero) { sum,line ->
                    val a=line.amount ?: Rational.zero
                    sum + if(estimated && line.dimension=="ml") a*Rational(density!!.toLong())/Rational(236588,1000) else a
                }
                GroceryRow(name,dim,q.takeUnless { dim=="raw" },parts,estimated)
            }
        }.sortedBy { it.id }
}
