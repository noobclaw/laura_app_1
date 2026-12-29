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

@Composable fun Kitchen.Filters() {
    Text(t("equipment"),fontWeight=FontWeight.Bold)
    Strip { appliances.forEach { key ->
        Pill(t(key),key in w.gear) { update(w.copy(gear=if(key in w.gear) w.gear-key else w.gear+key)) }
    } }
    Text(t("exclude"),fontWeight=FontWeight.Bold)
    Strip {
        listOf("peanuts","shellfish","tree_nuts","milk","eggs","soy","sesame","wheat","fish").forEach { tag ->
            val keys=w.exclusions
            Pill(t(tag),tag in keys) {
                update(w.copy(exclude=(if(tag in keys) keys-tag else keys+tag).sorted().joinToString(", ")))
            }
        }
    }
    Field(t("exclude")+" · CSV",w.exclude) { update(w.copy(exclude=it)) }
    Flag(t("strict_mode"),w.strict) { update(w.copy(strict=it)) }
}
@Composable fun Kitchen.RecipesView() {
    var query by remember { mutableStateOf("") }
    Field(t("search"),query) { query=it }
    Filters()
    val icons=mapOf(Action.web to Icons.Outlined.Link,Action.scan to Icons.Outlined.DocumentScanner,
        Action.bulk to Icons.Outlined.Folder,Action.paste to Icons.Outlined.ContentPaste,Action.manual to Icons.Outlined.Add)
    icons.entries.chunked(2).forEach { group ->
        Strip { group.forEach { (a,icon) -> Pill(t(a.name),icon=icon) { if(gate(a)) page=a.name } } }
    }
    val suggestions=remember(w.gear,w.exclude,w.strict,w.recipes) { w.suggestions }
    suggestions.filter { it.title.contains(query,true) }.forEach { r ->
        Box(Modifier.clickable { draft=r; page="recipe" }) {
            Tile {
                Heading(r.title)
                val state=RecipeFilterEngine.tag(r,w.exclusions)
                Text(t(state.name.lowercase())+" · "+(r.prepMinutes+r.cookMinutes)+" min · "+r.servings+" "+t("servings"),
                    color=if(state==MatchState.Unknown) honey else sage,fontSize=13.sp)
            }
        }
    }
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
                var open by remember { mutableStateOf(false) }
                Pill(t("original")+" ⌄") { open=!open }
                if(open) Text(source)
            }
            RecipeForm(r,action,image)
        }
        b!=null -> {
            val p=b.preview(w.all,if(store.pro) Int.MAX_VALUE else 10-quota.bulk)
            val summary=b.total.toString()+" · "+t("imported")+" "+p.imported.size+" · "+t("skipped")+" "+p.skipped+" · "+t("failed")+" "+b.failed
            Heading(t("preview"))
            Text(summary)
            b.recipes.take(10).forEach { recipe ->
                var open by remember { mutableStateOf(false) }
                Pill(recipe.title+" ⌄") { open=!open }
                if(open) Text((recipe.ingredients+recipe.directions).joinToString("\n"))
            }
            if(p.remaining>0) Pill("Panlio Pro · +"+p.remaining) { wall="bulk" }
            MainButton(t("save"),p.imported.isNotEmpty()) {
                if(gate(Action.bulk) && update(w.copy(recipes=w.recipes+p.imported))) {
                    commit(Action.bulk,p.imported.size); result=summary
                }
            }
        }
        action==Action.scan -> {
            Pill(t("photo")) { photo.launch("image/*") }
            Pill(t("camera")) {
                if(activity.checkSelfPermission(Manifest.permission.CAMERA)==PackageManager.PERMISSION_GRANTED) shoot()
                else permission.launch(Manifest.permission.CAMERA)
            }
        }
        action==Action.bulk -> MainButton(".paprikarecipes · JSON · TXT · .mealpack") { file.launch(arrayOf("*/*")) }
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
    if(Data.starters.any { it.id==r.id }) {
        Heading(r.title)
        Text(r.servings.toString()+" "+t("servings")+" · "+(r.prepMinutes+r.cookMinutes)+" min")
        Tile { Text(r.ingredients.joinToString("\n")) }
        Tile { Text(r.directions.joinToString("\n\n")) }
        Text(r.adaptedFrom.orEmpty(),fontSize=12.sp)
        return
    }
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
    MainButton(t("save"),r.valid) {
        if(!gate(action)) return@MainButton
        val existing=w.recipes.any { it.id==r.id }
        if(!existing && w.all.any { it.title.trim().equals(r.title.trim(),true) }) { error="skipped"; return@MainButton }
        val clean=r.copy(ingredients=r.ingredients.filter { it.isNotBlank() },directions=r.directions.filter { it.isNotBlank() })
        if(update(w.copy(recipes=if(existing) w.recipes.map { if(it.id==r.id) clean else it } else w.recipes+clean))) {
            if(!existing) commit(action,1)
            back()
        }
    }
}
