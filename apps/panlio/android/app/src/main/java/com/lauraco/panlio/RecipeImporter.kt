package com.lauraco.panlio

import android.content.Context
import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.*
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.zip.GZIPInputStream
import java.util.zip.ZipInputStream

data class Preview(val imported:List<Recipe>,val skipped:Int,val remaining:Int)
data class Batch(val recipes:List<Recipe>,val failed:Int) {
    fun withCopies(existing:List<Recipe>,suffix:String):Batch {
        val used=existing.map { it.title.trim().lowercase() }.toMutableSet()
        val renamed=recipes.map { entry ->
            var result=entry
            var number=1
            while (!used.add(result.title.trim().lowercase())) {
                result=entry.copy(id=java.util.UUID.randomUUID().toString(),title=entry.title+" · "+suffix+" "+number)
                number++
            }
            result
        }
        return Batch(renamed,failed)
    }
    val total get() = recipes.size+failed
    fun preview(existing:List<Recipe>,limit:Int):Preview {
        val known=existing.map { it.title.trim().lowercase() }.toMutableSet()
        val unique=recipes.filter { known.add(it.title.trim().lowercase()) }
        val accepted=unique.take(limit.coerceAtLeast(0))
        return Preview(accepted,recipes.size-accepted.size,unique.size-accepted.size)
    }
}
fun InputStream.bounded(limit:Int):ByteArray {
    val out=java.io.ByteArrayOutputStream()
    val buf=ByteArray(8192)
    while(true) {
        val n=read(buf)
        if(n<0) break
        require(out.size()+n<=limit)
        out.write(buf,0,n)
    }
    return out.toByteArray()
}
object RecipeImporter {
    suspend fun web(address:String) = withTimeout(8000) {
        withContext(Dispatchers.IO) {
            val url=URL(address.trim())
            require(url.protocol in listOf("https","http"))
            val c=url.openConnection() as HttpURLConnection
            try {
                c.setRequestProperty("User-Agent","Panlio/1.0 (Android recipe importer)")
                c.setRequestProperty("Accept","text/html")
                c.connectTimeout=8000
                c.readTimeout=8000
                require(c.responseCode in 200..299)
                c.inputStream.use { html(it.bounded(8000000).decodeToString()) }
            } finally { c.disconnect() }
        }
    }
    private val entity = Regex("""&(#(?:[xX][0-9a-fA-F]+|\d+)|[a-zA-Z0-9]+);""")
    private fun clean(s: String) = s.replace(Regex("<[^>]+>")," ").replace(entity) { m ->
        val key = m.groupValues[1]
        val code = when {
            key.startsWith("#x",true) -> key.drop(2).toIntOrNull(16)
            key.startsWith("#") -> key.drop(1).toIntOrNull()
            else -> null
        }
        if (code != null && Character.isValidCodePoint(code) && code !in 0xd800..0xdfff)
            String(Character.toChars(code))
        else Data.entities[key] ?: m.value
    }.replace('\u00a0',' ').trim()

    private fun minutes(text: String?): Int {
        if (text == null) return 0
        val time = Regex("""(?i)PT(?:(\d{1,5})H)?(?:(\d{1,5})M)?""").find(text)?.groupValues
        return if (time == null) Regex("""\d{1,5}""").find(text)?.value?.toInt() ?: 0
            else (time[1].toIntOrNull() ?: 0)*60 + (time[2].toIntOrNull() ?: 0)
    }

    private fun scope(page: String): String {
        val root = Regex("""(?i)<([\w-]+)\b[^>]*\bitemtype\s*=\s*["']https?://schema\.org/Recipe/?["'][^>]*>""")
        val start = requireNotNull(root.find(page))
        val tokens = Regex("(?i)</?"+start.groupValues[1]+"\\b[^>]*>")
        var depth = 1
        for (hit in tokens.findAll(page,start.range.last+1)) {
            depth += if (hit.value.startsWith("</")) -1 else 1
            if (depth == 0) return page.substring(start.range.last+1,hit.range.first)
        }
        error("Incomplete Recipe")
    }
    private fun strings(e:JsonElement?):List<String> = when(e) {
        is JsonArray -> e.flatMap { strings(it) }
        is JsonObject -> strings(e["itemListElement"] ?: e["text"] ?: e["name"])
        is JsonPrimitive -> e.contentOrNull?.lines()?.map { clean(it) }?.filter { it.isNotBlank() }.orEmpty()
        else -> emptyList()
    }
    private fun extract(e:JsonElement,schema:Boolean):Recipe? {
        if(e is JsonArray) return e.firstNotNullOfOrNull { extract(it,schema) }
        if(e !is JsonObject) return null
        e["@graph"]?.let { extract(it,true) }?.let { return it }
        if(schema && strings(e["@type"]).none { it.substringAfterLast('/').equals("recipe",true) }) return null
        val count=Regex("[0-9]+").find((e["recipeYield"] ?: e["servings"]).toString())?.value?.toIntOrNull() ?: 1
        return Recipe(title=strings(e["name"] ?: e["title"]).firstOrNull().orEmpty(),servings=maxOf(1,count),
            prepMinutes=minutes(strings(e["prepTime"]).firstOrNull()),cookMinutes=minutes(strings(e["cookTime"]).firstOrNull()),
            ingredients=strings(e["recipeIngredient"] ?: e["ingredients"]),directions=strings(e["recipeInstructions"] ?: e["directions"])).takeIf { it.valid }
    }
    fun html(s:String):Recipe {
        for(m in Regex("""(?is)<script\b[^>]*application/ld\+json[^>]*>(.*?)</script\s*>""").findAll(s)) {
            runCatching { extract(Json.parseToJsonElement(m.groupValues[1]),true) }.getOrNull()?.let { return it }
        }
        val body = scope(s)
        fun props(key: String): List<String> {
            val prefix = """(?is)<([\w-]+)\b([^>]*\bitemprop\s*=\s*["']"""+key+"""["'][^>]*)>"""
            val attr = Regex("""(?i)\b(?:content|datetime)=["']([^"']+)["']""")
            val attrs = Regex(prefix).findAll(body).mapNotNull { attr.find(it.groupValues[2])?.groupValues?.get(1) }.toList()
            if (attrs.isNotEmpty()) return attrs.map { clean(it) }
            return Regex(prefix+"""(.*?)</\1\s*>""").findAll(body).map { clean(it.groupValues[3]) }.toList()
        }
        val count = Regex("[0-9]+").find(props("recipeYield").firstOrNull().orEmpty())?.value?.toIntOrNull()
        return Recipe(title=props("name").firstOrNull().orEmpty(), servings=maxOf(1,count ?: 1),
            prepMinutes=minutes(props("prepTime").firstOrNull()), cookMinutes=minutes(props("cookTime").firstOrNull()),
            ingredients=props("recipeIngredient"), directions=props("recipeInstructions")).also { require(it.valid) }
    }
    fun text(s:String,ocr:Boolean=false):Recipe {
        var title=""
        var servings=1
        var prep=0
        var cook=0
        var section=0
        val ing=mutableListOf<String>()
        val steps=mutableListOf<String>()
        for(line in s.lines().map { it.trim() }.filter { it.isNotBlank() }) {
            val key=line.lowercase().trim(':',' ')
            when {
                key in listOf("ingredients","材料","食材","zutaten","ingrédients","ingredientes","ingredienti","재료") -> section=1
                key in listOf("directions","instructions","method","步骤","步驟","作り方","zubereitung","préparation","preparación","preparo","preparazione","조리법") -> section=2
                key.startsWith("servings") || key.startsWith("serves") -> servings=Regex("[0-9]+").find(line)?.value?.toIntOrNull() ?: 1
                key.startsWith("prep:") -> prep=minutes(key)
                key.startsWith("cook:") -> cook=minutes(key)
                section==2 -> steps+=line
                section==0 && title.isEmpty() -> title=line.replace(Regex("(?i)^Title: *"),"")
                else -> ing+=line
            }
        }
        return Recipe(title=title,servings=maxOf(1,servings),prepMinutes=prep,cookMinutes=cook,ingredients=ing,directions=steps,unverified=ocr)
    }
    // Bundled Latin model only. The scan screen offers editable paste for other scripts.
    fun recognize(context:Context,uri:Uri,done:(Recipe?)->Unit) {
        val client=TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        runCatching {
            client.process(InputImage.fromFilePath(context,uri)).addOnCompleteListener { task ->
                client.close()
                done(if(task.isSuccessful && task.result.text.isNotBlank()) text(task.result.text,true) else null)
            }
        }.onFailure { client.close(); done(null) }
    }
    fun batch(bytes:ByteArray):Batch {
        val recipes=mutableListOf<Recipe>()
        var failed=0
        fun accept(r:Recipe?) { if(r?.valid==true) recipes+=r else failed++ }
        if(bytes.size>=2 && bytes[0].toInt()==80 && bytes[1].toInt()==75) {
            ZipInputStream(bytes.inputStream()).use { zip ->
                var used=0L
                while(true) {
                    val entry=zip.nextEntry ?: break
                    if(!entry.name.startsWith("__MACOSX/") && entry.name.endsWith(".paprikarecipe",true)) {
                        val gzip=zip.bounded(8388608)
                        accept(runCatching {
                            val data=GZIPInputStream(gzip.inputStream()).use { it.bounded(8388608) }
                            used+=data.size
                            require(used<=67108864)
                            extract(Json.parseToJsonElement(data.decodeToString()),false)
                        }.getOrNull())
                    }
                    zip.closeEntry()
                }
            }
        } else {
            val s=bytes.decodeToString()
            when(val obj=runCatching { Json.parseToJsonElement(s) }.getOrNull()) {
                null -> s.replace("\r","").split("\n---\n").forEach { accept(text(it)) }
                else -> {
                    val items=obj as? JsonArray ?: (obj as? JsonObject)?.get("recipes") as? JsonArray ?: listOf(obj)
                    items.forEach { accept(extract(it,false)) }
                }
            }
        }
        require(recipes.isNotEmpty() || failed>0)
        return Batch(recipes,failed)
    }
}
