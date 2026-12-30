package com.lauraco.panlio

import android.content.Context
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable data class Grocery(val name:String, val aisle:String, val aliases:List<String>, val allergenTags:List<String>, val densityGramsPerUsCup:Int?=null)
@Serializable data class Catalog(val ingredients:List<Grocery>,val unitAliases:Map<String,String>,val factors:Map<String,String>,val fractions:Map<String,String>,val aisles:List<String>,
    val displayNames:Map<String,Map<String,String>>,
    val unitNames:Map<String,Map<String,String>>, val dimensions:Map<String,String>,
    val allergenWords:Map<String,String>)
object Data {
    val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    lateinit var catalog: Catalog
    lateinit var entities: Map<String,String>
    lateinit var starters: List<Recipe>
    lateinit var index: Map<String,Grocery>
    fun canonical(input:String,language:String):String {
        val name=input.trim().lowercase()
        return catalog.displayNames[language]?.entries?.firstOrNull { it.value.lowercase()==name }?.key
            ?: index[name]?.name ?: name
    }
    fun stock(raw:String,metric:Boolean,language:String):Ingredient {
        val line=IngredientParser.parse(raw,metric)
        val match=catalog.displayNames[language]?.entries?.firstOrNull { (_,display) ->
            line.name.endsWith(display,true) && line.name.dropLast(display.length).trim() in listOf("","de","di","d’")
        }
        return if (match==null) line else line.copy(name=match.key)
    }
    fun load(context: Context) {
        load { name -> context.assets.open(name).bufferedReader().use { it.readText() } }
    }
    fun load(read: (String)->String) {
        catalog = json.decodeFromString<Catalog>(read("ingredient_catalog.json"))
        entities = json.decodeFromString<Map<String,String>>(read("entities.json"))
        starters = json.decodeFromString<List<Recipe>>(read("starter_recipes.json"))
        index = buildMap { for (x in catalog.ingredients) for (key in x.aliases+x.name) put(key,x) }
    }
}
data class Ingredient(val name:String,val unit:String,val dimension:String,val raw:String,val source:String,val low:Rational?,val high:Rational?,val factor:Rational,val scaled:Boolean=false,
    val metric:Boolean=false, val pack:String="") {
    val stockDimension get() = if (low == null) Data.catalog.dimensions[name] ?: dimension else dimension
    val item get() = Data.index[name]
    val amount get() = if(high==null) low?.times(factor) else null
    val signatureQuantity: String get() {
        val value = low ?: return raw
        return value.toString()+(high?.let { "–"+it } ?: "")+(if (dimension=="each") "" else " "+unit)
    }
    val label: String get() {
        val value = low ?: return raw
        val forms = Data.catalog.unitNames["en"]?.get(unit)?.split("/") ?: listOf(unit)
        val noun = if (value <= Rational(1) && high == null) forms.first() else forms.last()
        return value.toString()+(high?.let { "–"+it } ?: "")+" "+noun
    }
}
object IngredientParser {
    private val quantity = Regex("""^((?:\d+\s+)?\d+/\d+|\d*\.?\d+)(?:\s*[-–]\s*((?:\d+\s+)?\d+/\d+|\d*\.?\d+))?\s*""")
    private val spec = Regex("""(?<=\d)\s*\(([\d./ ]+\s*(?:kg|g|oz|lb|ml|l))\)\s*""")
    private val prep = "of extra-virgin extra virgin boneless skinless shredded softened kosher unsalted large small finely chopped diced minced melted grated sliced hot washed scalded boiling salted cold thin fresh".split(" ")
    fun parse(raw:String, metric:Boolean=false, scale:Int=1, source:String="", denominator:Int=1): Ingredient {
        val expanded = Rational.expand(raw.lowercase())
        val pack = spec.find(expanded)?.groupValues?.get(1).orEmpty()
        val s = expanded.replace(spec, " ")
        val m = quantity.find(s)
        fun number(i:Int) = m?.groupValues?.get(i)?.let { Rational.parse(it)?.times(Rational(scale.toLong(), denominator.toLong())) }
        val low = number(1)
        var words = s.drop(m?.value?.length ?: 0).substringBefore(',').replace(".","").split(" ").filter { it.isNotEmpty() }
        var unit = "each"
        if(low!=null) for (k in 2 downTo 1) {
            if(words.size<=k) continue
            unit = Data.catalog.unitAliases[words.take(k).joinToString(" ")] ?: continue
            words = words.drop(k)
            break
        }
        while(words.size>1 && words.first() in prep && words.joinToString(" ") !in Data.index) words=words.drop(1)
        val key = words.joinToString(" ").removeSuffix(" to taste").replace("cooked oatmeal","oatmeal")
        val parts = (Data.catalog.factors[unit] ?: unit+" 1").split(" ")
        val factor = if(metric && unit=="cup") Rational(250) else requireNotNull(Rational.parse(parts[1]))
        return Ingredient(Data.index[key]?.name ?: key,unit,parts[0],raw,source,low,number(2),factor,scale!=denominator,metric,pack)
    }
}
