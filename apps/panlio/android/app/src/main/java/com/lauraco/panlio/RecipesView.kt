package com.lauraco.panlio

import androidx.compose.runtime.*
import androidx.compose.material3.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.ui.text.style.TextAlign
import android.Manifest
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.ui.graphics.asImageBitmap
import androidx.core.content.FileProvider
import kotlinx.coroutines.*
import java.io.File

private val allergens = setOf("peanuts","shellfish","tree_nuts","milk","eggs","soy","sesame","wheat","fish")

@Composable fun Kitchen.Equipment(compact:Boolean=false) {
    Text(t("equipment"),fontSize=13.sp,fontWeight=FontWeight.Bold)
    Strip {
        val keys=if (compact) listOf("stovetop","oven","one_pot") else appliances
        keys.forEach { key ->
            val owned=key in w.gear
            Box(Modifier.clickable { update(w.copy(gear=if (owned) w.gear-key else w.gear+key)) }) {
                Badge(t(key)+(if (owned) " ✓" else ""),if (owned) sage else MaterialTheme.colorScheme.onSurface)
            }
        }
    }
}

@Composable fun Kitchen.Filters() {
    var selected by remember { mutableStateOf(w.exclusions.intersect(allergens)) }
    var custom by remember { mutableStateOf((w.exclusions-allergens).joinToString(", ") { ingredient(it) }) }
    var strict by remember { mutableStateOf(w.strict) }
    Equipment()
    Heading(t("exclude"))
    Strip {
        allergens.forEach { tag ->
            Pill(t(tag),tag in selected) { selected=if (tag in selected) selected-tag else selected+tag }
        }
    }
    Field(t("exclude"),custom) { custom=it }
    Flag(t("strict_mode"),strict) { strict=it }
    MainButton(t("save")) {
        val list=(selected.sorted()+custom).filter { it.isNotBlank() }
        if (update(w.copy(exclude=list.joinToString(", "),strict=strict))) back()
    }
}

@Composable fun recipeColor(r:Recipe) = when {
    "oven" in r.equipment && r.equipment.size > 1 -> terra
    "oven" in r.equipment || r.category=="Breakfast" -> ochre
    else -> sage
}

@Composable private fun Kitchen.Summary(r:Recipe) {
    val category=when(r.category) {
        "Quick 20-Min" -> "quick"
        "Budget Staples" -> "staples"
        "Batch Prep" -> "batch"
        "Breakfast","Lunch","Dinner" -> r.category.lowercase()
        else -> "recipe"
    }
    val gear=r.equipment.joinToString(" + ") { t(it) }
    val meta=listOf(t(category),gear,time(r),serves(Rational(r.servings.toLong())))
    Column {
        Text(meta.filter { it.isNotBlank() }.joinToString(" · "),fontSize=12.sp,lineHeight=16.sp)
        Text(r.titleIn(w.language),fontFamily=inter,fontWeight=FontWeight.Bold)
        if (RecipeFilterEngine.tag(r,w.exclusions)==MatchState.Unknown) Badge(t("unknown"),honey)
    }
}

@Composable fun Kitchen.RecipesView(picking:Boolean=false) {
    var query by remember { mutableStateOf("") }
    var slot by remember { mutableIntStateOf(2) }
    val suggestions by produceState(emptyList<Recipe>(),w.recipes,w.gear,Pair(w.exclude,w.strict)) {
        val snapshot=w
        value=withContext(Dispatchers.Default) { snapshot.suggestions }
    }
    val language=w.language
    val results by produceState(emptyList<Recipe>(),query,suggestions,language) {
        val needle=query
        val source=suggestions
        value=withContext(Dispatchers.Default) {
            source.filter { r ->
                r.titleIn(language).contains(needle,true) || r.ingredients.any {
                    it.contains(needle,true) || r.ingredientIn(it,language).contains(needle,true)
                }
            }
        }
    }
    val target=picker.ifEmpty { "$week/$day/$slot" }
    LazyColumn(Modifier.fillMaxSize(),contentPadding=PaddingValues(16.dp),verticalArrangement=Arrangement.spacedBy(10.dp)) {
        item {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(t(if (picking) "picker" else "recipes"),Modifier.weight(1f),fontSize=26.sp,fontWeight=FontWeight.Bold)
                if (!picking) TextButton(onClick={ page="manual" }) { Text("+ "+t("manual")) }
            }
            if (picking && picker.isEmpty()) {
                Text(dayName(day))
                Slots(slot) { slot=it }
            }
            OutlinedTextField(value=query,onValueChange={ query=it },singleLine=true,modifier=Modifier.fillMaxWidth(),
                shape=RoundedCornerShape(18.dp),placeholder={ Text(t("search"),maxLines=1) },
                leadingIcon={ Icon(Icons.Outlined.Search,null) },trailingIcon={
                    if (!picking) IconButton(onClick={ page="filters" }) { Icon(Icons.Outlined.Tune,t("filters")) }
                })
        }
        if (!picking) item {
            Equipment(true)
            if (w.exclusions.isNotEmpty() || w.strict) {
                val tags=w.exclusions.joinToString(", ") { if (it in allergens) t(it) else ingredient(it) }
                Badge(t("exclude")+" · "+tags+if (w.strict) " · "+t("strict_mode") else "",sage)
            }
            Text(t("import_recipes"),Modifier.padding(vertical=8.dp),fontWeight=FontWeight.Bold)
            ImportBar()
        }
        items(results,key={ it.id }) { r ->
            Tile {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Box(Modifier.size(5.dp,44.dp).background(recipeColor(r),RoundedCornerShape(50)))
                    Box(Modifier.weight(1f).clickable {
                        if (picking) {
                            if (update(w.copy(meals=w.meals+(target to Meal(r.id))))) back()
                        } else { draft=r; page="recipe" }
                    }.padding(start=10.dp)) { Summary(r) }
                    if (!picking) IconButton(onClick={ draft=r; page="schedule" }) {
                        Icon(Icons.Outlined.AddTask,t("schedule"),tint=terra)
                    } else if (target in w.meals) Badge(t("swap"),honey)
                }
            }
        }
    }
}

@Composable private fun Kitchen.ImportBar() {
    val icons=mapOf(Action.web to Icons.Outlined.Public,Action.scan to Icons.Outlined.DocumentScanner,
        Action.bulk to Icons.Outlined.Archive,Action.paste to Icons.Outlined.ContentPaste)
    Tile {
        Row {
            icons.forEach { (action,icon) ->
                Column(Modifier.weight(1f).clickable { if (gate(action)) page=action.name },
                    horizontalAlignment=Alignment.CenterHorizontally) {
                    Icon(icon,null,tint=terra)
                    Text(t(action.name),fontSize=12.sp,lineHeight=15.sp,textAlign=TextAlign.Center)
                }
            }
        }
    }
}

@Composable private fun Kitchen.Slots(slot:Int,select:(Int)->Unit) {
    Strip { slots.forEachIndexed { i,key -> Pill(t(key),slot==i) { select(i) } } }
}

@Composable fun Kitchen.Schedule(r:Recipe) {
    var slot by remember { mutableIntStateOf(2) }
    Summary(r)
    Strip { repeat(7) { i -> Pill(dayName(i),day==i) { day=i } } }
    Slots(slot) { slot=it }
    val target="$week/$day/$slot"
    MainButton(t(if (target in w.meals) "swap" else "schedule")) {
        if (update(w.copy(meals=w.meals+(target to Meal(r.id))))) { tab=0; back() }
    }
}

@Composable fun Kitchen.CookMode(r:Recipe) {
    var confirm by remember { mutableStateOf(false) }
    val completed=remember { mutableStateListOf<Int>() }
    Heading(r.titleIn(w.language))
    Strip {
        Badge(time(r),sage)
        Badge(serves(Rational(r.servings.toLong())),sage)
        r.equipment.forEach { Badge(t(it),sage) }
    }
    MainButton(t("schedule")) { page="schedule" }
    Heading(t("ingredients"))
    Tile {
        r.ingredients.forEachIndexed { i,line ->
            Row(verticalAlignment=Alignment.CenterVertically) {
                Checkbox(checked=i in completed,onCheckedChange={ tap(); if (it) completed.add(i) else completed.remove(i) })
                Text(r.ingredientIn(line,w.language))
            }
        }
    }
    Heading(t("directions"))
    r.directions.forEachIndexed { i,line ->
        Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            Badge((i+1).toString(),sage)
            Text(line)
        }
    }
    Pill(t("duplicate")) {
        draft=r.copy(id=java.util.UUID.randomUUID().toString(),titles=null,title=r.titleIn(w.language)+" · "+t("copy_name"))
        page="manual"
    }
    if (w.recipes.any { it.id==r.id }) {
        Pill(t("edit")) { page="manual" }
        TextButton(onClick={ confirm=true }) { Text(t("delete_recipe"),color=MaterialTheme.colorScheme.error) }
    }
    if (confirm) AlertDialog(onDismissRequest={ confirm=false },title={ Text(t("delete_recipe")) },
        text={ Text(r.title) },dismissButton={ TextButton(onClick={ confirm=false }) { Text(t("cancel")) } },
        confirmButton={ TextButton(onClick={ if (update(w.deleteRecipe(r.id))) back() }) {
            Text(t("delete_recipe"),color=MaterialTheme.colorScheme.error)
        } })
}

fun Kitchen.bytes(uri:Uri)=requireNotNull(activity.contentResolver.openInputStream(uri)).use { it.bounded(67108864) }
fun Kitchen.exportUri(file:File):Uri=FileProvider.getUriForFile(activity,activity.packageName+".cards",file)
fun Kitchen.exportFile(name:String)=File(File(activity.cacheDir,"exports").apply { mkdirs() },name)

@Composable fun Kitchen.ImportView() {
    val action=Action.entries.firstOrNull { it.name==page } ?: Action.manual
    var source by remember { mutableStateOf("") }
    var image by remember { mutableStateOf<Uri?>(null) }
    var batch by remember { mutableStateOf<Batch?>(null) }
    var result by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val scope=rememberCoroutineScope()
    fun scan(uri:Uri?) {
        if(uri==null) return
        image=uri
        busy=true
        RecipeImporter.recognize(activity,uri) { recipe ->
            busy=false
            if(page=="scan") {
                if(recipe==null) error="fallback" else draft=recipe
            }
        }
    }
    val photo=rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { scan(it) }
    val uri=remember { exportUri(exportFile("scan.jpg")) }
    val camera=rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { if(it) scan(uri) }
    fun shoot() { runCatching { camera.launch(uri) }.onFailure { error="fallback" } }
    val permission=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { if(it) shoot() else error="fallback" }
    val file=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { path ->
        if(path!=null) scope.launch {
            busy=true
            try {
                val data=withContext(Dispatchers.IO) { bytes(path) }
                val backup=if(data.firstOrNull()==80.toByte()) null else withContext(Dispatchers.Default) { runCatching { Workspace.decode(data) }.getOrNull() }
                if(backup!=null) { pending=backup; page="settings" }
                else batch=withContext(Dispatchers.Default) { RecipeImporter.batch(data) }
            } catch(e:Exception) { if(isActive) error="fallback" }
            finally { busy=false }
        }
    }
    val r=draft
    val b=batch
    when {
        busy -> CircularProgressIndicator()
        result.isNotBlank() -> Text(result)
        r!=null -> {
            if(source.isNotEmpty()) {
                var expanded by remember { mutableStateOf(false) }
                Pill(t("original")+" ⌄") { expanded=!expanded }
                if(expanded) Text(source)
            }
            RecipeForm(r,action,image)
        }
        b!=null -> {
            val p=b.preview(w.all,if(store.pro) Int.MAX_VALUE else 10-quota.bulk)
            val summary=b.total.toString()+" · "+t("imported")+" "+p.imported.size+" · "+t("skipped")+" "+p.skipped+" · "+t("failed")+" "+b.failed
            Heading(t("preview"))
            Text(summary)
            if (p.skipped > p.remaining) {
                Badge(t("duplicate_message"),honey)
                Pill(t("save_copy")) { batch=b.withCopies(w.all,t("copy_name")) }
            }
            b.recipes.take(10).forEach { recipe ->
                var expanded by remember { mutableStateOf(false) }
                Pill(recipe.title+" ⌄") { expanded=!expanded }
                if(expanded) Text((recipe.ingredients+recipe.directions).joinToString("\n"))
            }
            if(p.remaining>0) Pill("Panlio Pro · +"+p.remaining) { wall="bulk" }
            MainButton(t("save"),p.imported.isNotEmpty()) {
                if(gate(Action.bulk) && update(w.copy(recipes=w.recipes+p.imported))) {
                    commit(Action.bulk,p.imported.size); result=summary
                }
            }
        }
        action==Action.scan -> {
            Text(t("ocr_note"))
            Pill(t("paste")) { page="paste" }
            Pill(t("photo")) { photo.launch("image/*") }
            Pill(t("camera")) {
                if(activity.checkSelfPermission(Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED) shoot()
                else permission.launch(Manifest.permission.CAMERA)
            }
        }
        action==Action.bulk -> MainButton(t("archive_hint")) { file.launch(arrayOf("*/*")) }
        action==Action.manual -> RecipeForm(remember { Recipe() },action,null)
        else -> {
            Field(t(action.name),source,action==Action.paste) { source=it }
            if(action==Action.web) Strip {
                Pill(t("paste")) { page="paste" }
                Pill(t("scan")) { if(gate(Action.scan)) page="scan" }
            }
            MainButton(t("preview"),source.isNotBlank()) {
                scope.launch {
                    busy=true
                    try { draft=if(action==Action.web) RecipeImporter.web(source) else RecipeImporter.text(source) }
                    catch(e:Exception) { if(isActive) error="fallback" }
                    finally { busy=false }
                }
            }
        }
    }
}
@Composable fun Kitchen.RecipeForm(original:Recipe,action:Action,image:Uri?) {
    var r by remember(original) { mutableStateOf(original) }
    if(image!=null) {
        val bitmap=remember(image) { runCatching {
            activity.contentResolver.openInputStream(image)?.use { BitmapFactory.decodeStream(it,null,BitmapFactory.Options().apply { inSampleSize=3 }) }
        }.getOrNull() }
        if(bitmap!=null) Image(bitmap.asImageBitmap(),t("photo"),Modifier.fillMaxWidth().heightIn(max=360.dp))
    }
    var duplicate by remember { mutableStateOf(false) }
    Field(t("title"),r.title) { r=r.copy(title=it) }
    Strip {
        Pill("−") { r=r.copy(servings=maxOf(1,r.servings-1)) }
        Text(t("servings")+" "+r.servings)
        Pill("＋") { r=r.copy(servings=minOf(10000,r.servings+1)) }
    }
    Field(t("ingredients"),r.ingredients.joinToString("\n"),true) { r=r.copy(ingredients=it.lines()) }
    Field(t("directions"),r.directions.joinToString("\n"),true) { r=r.copy(directions=it.lines()) }
    Strip { appliances.forEach { key ->
        Pill(t(key),key in r.equipment) { r=r.copy(equipment=if(key in r.equipment) r.equipment-key else r.equipment+key) }
    } }
    if(action==Action.scan || original.unverified==true) Flag(t("confirmed"),r.unverified!=true) { r=r.copy(unverified=!it) }
    fun save(copy:Boolean) {
        if (!gate(action)) return
        val titles=w.all.filter { it.id!=r.id }.map { it.title.trim().lowercase() }.toSet()
        var clean=r.copy(ingredients=r.ingredients.filter { it.isNotBlank() },directions=r.directions.filter { it.isNotBlank() })
        if (copy) {
            val title=generateSequence(1) { it+1 }.map { r.title+" · "+t("copy_name")+" "+it }.first { it.trim().lowercase() !in titles }
            clean=clean.copy(id=java.util.UUID.randomUUID().toString(),title=title)
        } else if (r.title.trim().lowercase() in titles) {
            duplicate=true
            return
        }
        val existing=w.recipes.any { it.id==clean.id }
        val recipes=if (existing) w.recipes.map { if (it.id==clean.id) clean else it } else w.recipes+clean
        if (update(w.copy(recipes=recipes))) {
            if (!existing) commit(action,1)
            back()
        }
    }
    MainButton(t("save"),r.valid) { save(false) }
    if (duplicate) AlertDialog(onDismissRequest={ duplicate=false },text={ Text(t("duplicate_message")) },
        confirmButton={ TextButton(onClick={ save(true) }) { Text(t("save_copy")) } },
        dismissButton={ TextButton(onClick={ duplicate=false }) { Text(t("cancel")) } })
}
