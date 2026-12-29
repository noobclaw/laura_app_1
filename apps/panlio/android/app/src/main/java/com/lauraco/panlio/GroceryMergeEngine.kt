package com.lauraco.panlio

data class GroceryRow(val name:String,val dimension:String,val amount:Rational?,val lines:List<Ingredient>,val estimated:Boolean) {
    val id get() = name+"|"+dimension
    val aisle get() = Data.index[name]?.aisle ?: "other"
    val signature get() = id+"|"+lines.map { it.source+it.raw+it.label+it.factor }.sorted().joinToString(";")
    val label: String get() {
        if(amount==null) return lines.joinToString(" · ") { it.label }
        if(lines.size==1 && !estimated) {
            val line=lines.first()
            return if(!line.scaled && listOf("medium ","chopped ","diced ").any { it in line.raw.lowercase() }) line.raw else line.label
        }
        if(dimension=="ml" && amount==Rational(1000)) return "1 L"
        return amount.display+(if(dimension=="each") "" else " "+dimension)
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
