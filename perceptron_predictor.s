.data 

activeBranch: 				.byte -1 # This is either the id of the currently executing branch or 0
.align 2							# Indexed by the id of the branch.
patternHistoryTable: 			.space  132	# pointers to the dynamically allocated arrays of weights for each branch instruction, max of 32 pointers + sentinel
globalHistoryRegister: 			.byte   0	
.align 2	
output: 				.word 	0
threshold: 				.byte 	127
.align 2	
numBranches:				.word 0
.align 2	
numBranchesExecuted:			.word 0
.align 2	
numCorrectPredictions:			.word 0

.include "common.s"

.text
# -----------------------------------------------------------------------------
# perceptronPredictor:
#
# Description:
#  	The primary function that prepares the input function to run with branch prediction.
#
# Arguments:
#	a0: Pointer to originalInstructionsArray
#	a1: Pointer to modifiedInstructionsArray
# 	a2: Pointer to instructionIndicatorsArray
#	a3: Pointer to numPriorInsertionsArray
#	
# Returns:
# 	None
#
# Register Usage:
#	a0: Array pointer for helper calls; allocation size (9), then allocated address; printResults argument
#	a1-a3: Array pointers for instrumentation calls; printResults arguments
#	a7: RARS sbrk syscall number (9)
#	s0: Base address of originalInstructionsArray
#	s1: Base address of modifiedInstructionsArray (also the address executed by jalr)
#	s2: Base address of instructionIndicatorsArray
#	s3: Base address of numPriorInsertionsArray
#	s4: Total number of conditional branches
#	s5: Current entry pointer in patternHistoryTable
#	s6: Number of weight arrays allocated so far
#	t0: Current indicator/weight pointer; global variable address; sentinel
#	t1: Sentinel, remaining weight initialization count, or reset value
#	t2: Current instruction indicator
#	t3: Branch flag extracted from current indicator (0 or 1)
#	sp: Stack frame (32 bytes); ra: saved return address
#
# -----------------------------------------------------------------------------	
perceptronPredictor:
    addi sp, sp, -32
    sw ra, 0(sp)
    sw s0, 4(sp)
    sw s1, 8(sp)
    sw s2, 12(sp)
    sw s3, 16(sp)
    sw s4, 20(sp)
    sw s5, 24(sp)
    sw s6, 28(sp)
    
    mv s0, a0
    mv s1, a1
    mv s2, a2
    mv s3, a3
    
    # fill the instruction indicators
    mv a0, s0
    mv a1, s2
    jal ra, fill_instructionIndicatorsArray
    
    # fill the prior insertions
    mv a0, s2
    mv a1, s3
    jal ra, fill_numPriorInsertionsArray
    
    fill modified instructions
    mv a0, s0
    mv a1, s1
    mv a2, s2
    mv a3, s3
    jal ra, fill_modifiedInstructionsArray
    
    li s4, 0  # number of branches
    mv t0, s2  # indicator array pointer
    li t1, -1  # sentinel
    
    countBranchesLoop:
        lb t2, 0(t0)
        beq t2, t1, countBranchesDone
        
        andi t3, t2, 1
        add s4, s4, t3  # t3 0 when no branch and 1 when branch
        
        add t0, t0, 1
        j countBranchesLoop
    
    countBranchesDone:
        la t0, numBranches
        sw s4, 0(t0)
    
    
    la s5, patternHistoryTable
    li s6, 0  # branch counter
    
    allocateWeightsLoop:
        beq s6, s4, allocateWeightsDone
        
        # allocate 9 bytes
        li a0, 9
        li a7, 9
        ecall
        
        sw a0, 0(s5)  # store returned pointer to PHT
        
        mv t0, a0
        li t1, 9
        
        initializeWeightsLoop:
            beqz t1, intializeWeightsLoopDone
            
            sb zero, 0(t0)
            addi t0, t0, 1
            addi t1, t1, -1
            j initializeWeightsLoop
        
        initializeWeightsLoopDone:
            addi s5, s5, 4
            addi s6, s6, 1
            j allocateWeightsLoop
    
    allocateWeightsDone:
        li t0, -1
        sw t0, 0(s5)
    
    
    la t0, globalHistoryRegister
    sb zero, 0(t0)
    
    la t0, activeBranch
    li t1, -1
    sb t1, 0(t0)
    
    la t0, numBranchesExecuted
    sw zero, 0(t0)
    
    la t0, numCorrectPrections
    sw zero, 0(t0)
    
    la output
    sw zero, 0(t0)
    
    jalr ra, 0(s1)
    
    mv a0, s1
    addi a1, s4, -1
    lw a2, numBranchesExecuted
    lw a3, numCorrectPredictions
    
    jal ra, printResults
    
    
    lw ra, 0(sp)
    lw s0, 4(sp)
    lw s1, 8(sp)
    lw s2, 12(sp)
    lw s3, 16(sp)
    lw s4, 20(sp)
    lw s5, 24(sp)
    lw s6, 28(sp)

    addi sp, sp, 32
    ret
            
        
        
# -----------------------------------------------------------------------------
# fill_instructionIndicatorsArray:
#
# Description:
#  	This function is responsible for filling insertionsIndicatorsArray.
#
# Arguments:
# 	a0: Pointer to originalInstructionsArray
#	a1: Pointer to instructionIndicatorsArray
# Returns:
# 	None
#
# Register Usage:
#	a0: Original array argument; encoded branch instruction and returned signed byte offset for getBranchImm
#	a1: Indicator array argument
#	s0: Base address of originalInstructionsArray
#	s1: Base address of instructionIndicatorsArray
#	s2: Current original instruction index
#	t0: Scaled instruction index/address, indicator address, or target index/address
#	t1: Current instruction word or target indicator byte
#	t2: Sentinel (-1), opcode, or current branch indicator byte
#	t3: Indicator entry address during initialization; branch opcode constant (0x63) during scan
#	sp: Stack frame (16 bytes); ra: saved return address
#
# -----------------------------------------------------------------------------		
fill_instructionIndicatorsArray:
    addi sp, sp, -16
    sw ra, 0(sp)
    sw s0, 4(sp)
    sw s1, 8(sp)
    sw s2, 12(sp)
    
    mv s0, a0  # instruction array
    mv s1, a1  # indicator array
    li s2, 0  # idx
    
    li t2, -1  # terminator
    
    initializeIndicator:
        slli t0, s2, 2
        add t0, s0, t0
        lw t1, 0(t0)  # current instruction
        
        add t3, s1, s2  # current idx in indicator array
        
        beq t1, t2, doneInit
        sb zero, 0(t3)
        addi s2, s2, 1
        j initializeIndicator
    
    
    doneInit:
        sb t2, 0(t3)
        li s2, 0
    
    indicatorLoop:
        slli t0, s2, 2
        add t0, s0, t0
        lw t1, 0(t0) # load instruction
        
        li t2, -1
        beq t1, t2, indicatorLoopDone
        
        # check opcode
        andi t2, t1, 0x7F
        li t3, 0x63
        bne t2, t3, indicatorNext
        
        # mark current ins as branch
        add t0, s1, s2
        lb t2, 0(t0)
        ori t2, t2, 1
        sb t2, 0(t0)
        
        # get branch imm
        mv a0, t1
        jal ra, getBranchImm
        
        # calc target index
        srai a0, a0, 2  # divide imm by 2 to get offset ins number
        add t0, s2, a0  # add that to current idx
        
        # mark taget inst
        add t0, s1, t0
        lb t1, 0(t0)
        ori t1, t1, 2
        sb t1, 0(t0)
        
        indicatorNext:
            addi s2, s2, 1
            j indicatorLoop
            
    indicatorLoopDone:
        lw ra, 0(sp)
        lw s0, 4(sp)
        lw s1, 8(sp)
        lw s2, 12(sp)
        addi sp, sp, 16
        ret
            
# -----------------------------------------------------------------------------
# fill_numPriorInsertionsArray:
#
# Description:
#  	This function is responsible for filling numPriorInsertionsArray.
#
# Arguments:
# 	a0: Pointer to instructionIndicatorsArray
#	a1: Pointer to numPriorInsertionsArray
#	
# Returns:
# 	None
#
# Register Usage:
#	a0: Current pointer into instructionIndicatorsArray (advances 1 byte)
#	a1: Current pointer into numPriorInsertionsArray (advances 4 bytes)
#	t0: Running total of inserted instructions
#	t1: Previous instruction indicator
#	t2: Current instruction indicator
#	t3: Masked indicator flag used in insertion checks
#	t6: End-of-array sentinel (-1)
#	ra: Return address (leaf function; no stack frame)
#
# -----------------------------------------------------------------------------		
fill_numPriorInsertionsArray:
    li t0, 0  # total count
    li t1, 0  # previous indicator
    li t6, -1  # sentinel
    
    priorInsertionLoop:
        lb t2, 0(a0)
        beq t2, t6, priorInsertionDone
        
        # check previous instruction
        andi t3, t1, 1
        beqz t3, checkTarget
        addi t0, t0, 4
        
        checkTarget:
            andi t3, t1, 2  # check if current ins is a target
            beqz t3, checkBranch
            addi t0, t0, 4
        
        checkBranch:
            andi t3, t1, 1
            beqz t3, storeInersions
            addi t0, t0, 7
        
        storeInsertions:
            sw t0, 0(a1)
            mv t1, t2  # make current as previous
            
            addi a0, a0, 1
            addi a1, a1, 4
            j priorInsertionLoop
    
    priorInsertionDone:
        sw t6, 0(a1)
        ret
            
    
# -----------------------------------------------------------------------------
# fill_modifiedInstructionsArray:
#
# Description:
#  	This function is responsible for filling modifiedInstructionsArray.
#	it copies instructions from originalInstructionsArray and adds newly created ones into modifiedInstructionsArray
#	by calling insertSetupInstructions and insertResolveInstructions
#
# Arguments:
#	a0: Pointer to originalInstructionsArray
#	a1: Pointer to modifiedInstructionsArray
#	a2: Pointer to instructionIndicatorsArray
# 	a3: Pointer to numPriorInsertionsArray 
#	
# Returns:
# 	None
#
# Register Usage:
#	s0: Pointer to originalInstructionsArray
#	s1: Pointer to modifiedInstructionsArray
#	s2: Pointer to instructionIndicatorsArray
# 	s3: Pointer to numPriorInsertionsArray 
#	s4: intermediate calculations
#	s5: indicator[i]
#	s6: originalinstruction[i]
#	s7: intermediate calculations
#	s8: intermediate calculations
#	s9: Branch ID
#
#	
# -----------------------------------------------------------------------------		
fill_modifiedInstructionsArray:	
	addi sp, sp, -44
	sw ra, 0(sp)
	sw s0, 4(sp)
	sw s1, 8(sp)
	sw s2, 12(sp)
	sw s3, 16(sp)
	sw s4, 20(sp)
	sw s5, 24(sp)
	sw s6, 28(sp)
	sw s7, 32(sp)
	sw s8, 36(sp)
	sw s9, 40(sp)
	
	mv s0, a0 #pointer to original
	mv s1, a1 #pointer to modified
	mv s2, a2 #pointer to indicator
	mv s3, a3 #pointer to start of numprior

	li s9, 0 #branch ID

	fillModifiedLoop:
		lb s5, 0(s2) #s5 <- indicator[i]
		li s4, -1
		beq s4, s5, fillModifiedEnd
		
		lw s6, 0(s0) #originalinstruction[i]
		
		li s7, 1
		beq s5, s7, insertBranch
		li s7, 2
		beq s5, s7, insertTarget
		li s7, 3
		beq s5, s7, insertTarget

		#check if instruction is a jal
		andi s4, s6, 0x7F #s4 <- opcode of instruction
		li s7, 0x6f
		beq s4, s7, insertJAL

		j insertNone
		
		insertBranch:
		mv a0, s1 #a0 <- Pointer to the location in modifiedInstructionsArray to store the sequence of setup instructions
		mv a1, s9 #a1 <- Branch id
		jal ra, insertSetupInstructions
		addi s1, s1, 28 #increment modified pointer by 28 (7 instructions)

		#get immediate
		mv a0, s6 #a0 <- branch instruction
		jal ra, getBranchImm
		
		#calculate inserted instructions
		add s8, s3, a0 #s8 <- &numprior[target] = numprior[branch] + immediate
		lw s8, 0(s8) 
		lw s7, 0(s3)
		sub s8, s8, s7 #s8 <- numprior[target] - numprior[branch]
		addi s8, s8, -4	#s8 <- subtract 4 instructions for resolve(1)
		
		#subtract setup instructions if branch
		srai s4, a0, 2 #s4 <- immediate //4
		add s4, s4, s2 #s4 <- instructionindicator[i] +/- immediate//4
		lb s4, 0(s4) #s4 <- instrunctionindicator[target]
		li s7, 3
		bne s4, s7, skipSubtractSetup
		addi s8, s8, -7
		skipSubtractSetup:
		
		slli s8, s8, 2 #s8 <- (total instructions inserted)*4 = added offset

		add a1, a0, s8 #s8 <- new immediate = immediate + added offset
		mv a0, s6
		jal ra, setBranchImm
		
		#insert branch instruction
		sw a0, 0(s1)
		addi s1, s1, 4 #increment modified pointer
		addi s9, s9, 1 #increment branch ID

		#insert resolve(-1)
		mv a0, s1
		li a1, 0
		jal ra, insertResolveInstructions
		addi s1, s1, 16 #increment modified pointer by 16 (4 instructions)
		
		j insertDone

		insertTarget:
		#insert resolve(1)
		mv a0, s1
		li a1, 1
		jal ra, insertResolveInstructions
		addi s1, s1, 16 #increment modified pointer by 16 (4 instructions)
		
		#jump to insert branch if target is a branch
		li s7, 3
		beq s5, s7, insertBranch
		
		#jump to insert jal if target is a jal
		andi s4, s6, 0x7F #s4 <- opcode of instruction
		li s7, 0x6f
		beq s4, s7, insertJAL
		
		#insert target instruction
		sw s6, 0(s1) 
		addi s1, s1, 4
			
		j insertDone

		insertJAL:
		#get immediate
		mv a0, s6 #a0 <- branch instruction
		jal ra, getJalImm
		
		#calculate inserted instructions
		add s8, s3, a0 #s8 <- &numprior[target] = numprior[branch] + immediate
		lw s8, 0(s8) 
		lw s7, 0(s3)
		sub s8, s8, s7 #s8 <- numprior[target] - numprior[branch]
		
		#subtract setup instructions if branch
		srai s4, a0, 2 #s4 <- immediate //4
		add s4, s4, s2 #s4 <- instructionindicator[i] +/- immediate//4
		lb s4, 0(s4) #s4 <- instrunctionindicator[target]
		
		li s7, 3
		beq s4, s7, subtractSetup
		li s7, 1
		beq s4, s7, subtractSetup
		j skipSubtractSetup2
		
		subtractSetup:
		addi s8, s8, -7
		skipSubtractSetup2:
		
		
		slli s8, s8, 2 #s8 <- (total instructions inserted)*4 = added offset

		add a1, a0, s8 #s8 <- new immediate = immediate + added offset
		mv a0, s6
		
		jal ra, setJalImm
		
		#insert jal instruction
		sw a0, 0(s1)
		addi s1, s1, 4 #increment modified pointer

		j insertDone

		insertNone:
		#insert instruction
		sw s6, 0(s1) 
		addi s1, s1, 4
			
		
		insertDone:
		addi s0, s0, 4 #increments originalinstruction array
		addi s2, s2, 1 #increments instruction indicator byte array
		addi s3, s3, 4 #increments num prior array
		j fillModifiedLoop
	


	fillModifiedEnd:
	li s4, -1
	sw s4, 0(s1)
	
	lw ra, 0(sp)
	lw s0, 4(sp)
	lw s1, 8(sp)
	lw s2, 12(sp)
	lw s3, 16(sp)
	lw s4, 20(sp)
	lw s5, 24(sp)
	lw s6, 28(sp)
	lw s7, 32(sp)
	lw s8, 36(sp)
	lw s9, 40(sp)
	addi sp, sp, 44
	ret
	
	
# -----------------------------------------------------------------------------
# makePrediction:
#
# Description:
#  	Makes a prediction on whether a particular branch will be taken or not taken given a branch id
#	Stores prediction in output global variable
#
# Arguments:
# 	a0: Branch id
#	
# Returns:
# 	None
#
# Register Usage:
#	a0: Branch ID (index into patternHistoryTable)
#	t0: PHT entry address, current weight pointer, or global variable address
#	t1: Branch ID byte offset, unsigned global history byte, or executed-branch count
#	t2: Running prediction sum (initialized to bias weight)
#	t3: History bit index, from 7 down to 0
#	t4: Extracted history bit (0 or 1)
#	t5: Current signed weight
#	ra: Return address (leaf function; no stack frame)
#
# -----------------------------------------------------------------------------			
makePrediction:
    la t0, patternHistoryTable
    slli t1, a0, 2
    add t0, t0, t1  # go to the id index in PHT
    lw t0, 0(t0)  # get the weights for that branch
    
    la t1, globalHistoryRegister
    lbu t1, 0(t1)  # load the 8 bits from GSR
    
    lb t2, 0(t0)  # start sum with first weight since 1st bit GSR is 1
    addi t0, t0, 1
    
    li t3, 7  # start from bit 7
    
    makePredictionLoop:
        bltz t3, makePredictionDone
        
        srl t4, t1, t3
        andi t4, t4, 1  # extract bit i for GSR
        
        # extract weight i
        lb t5, 0(t0)
        
        beqz t4, subtractWeight
        add t2, t2, t5
        j predictionNext
        
        subtractWeight:
            sub t2, t2, t5
            
        predictionNext:
            addi t3, t3, -1
            addi t0, t0, 1
            j makePredictionLoop
        
    makePredictionDone:
        la t0, output
        sw t2, 0(t0)  # store the sum in global output
        
        la t0, numBranchesExecuted
        lw t1, 0(t0)
        addi t1, t1, 1
        sw t1, 0(t0)
        
        ret
        
        
        
# -----------------------------------------------------------------------------
# trainPredictor:
#
# Description:
#  	Trains the perceptron corresponding to the branch id stored in activeBranch.
#
# Arguments:
#	a0: Actual branch outcome (1 if taken, else -1)
#	
# Returns:
# 	None
#
# Register Usage:
#	a0: Actual branch outcome (+1 taken, -1 not taken)
#	t0: Global variable address, PHT entry address, or current weight pointer
#	t1: Active branch ID, PHT byte offset, unsigned history byte, or reset value (-1)
#	t2: Sentinel, prediction output/absolute confidence, or current/updated signed weight
#	t3: Predicted outcome (+1/-1), then history bit index (7 down to 0)
#	t4: Correct-predictions counter address, threshold, history input, or weight adjustment
#	t5: Correct-predictions counter value
#	ra: Return address (leaf function; no stack frame)
#
# -----------------------------------------------------------------------------	
trainPredictor:
    la t0, activeBranch
    lb t1, 0(t0)
    li t2, -1
    beq t1, t2, trainPredictorDone  # if active branch is -1 done
    
    lw t2, output
    li t3, 1
    bgez t2, checkCorrect
    li t3, -1
    
    checkCorrect:
        bne t3, a0, updateWeights  # wrong prediction
        
        # correct prediction, increment counter
        la t4, numCorrectPredictions
        lw t5, 0(t4)
        addi t5, t5, 1
        sw t5, 0(t4)
        
        bgez t2, checkThreshold
        neg t2, t2
        
        checkThreshold:
       	    lb t4, threshold
       	    bgt t2, t4, updateHistory
        
        
        updateWeights:
            la t0, patternHistoryTable
            slli t1, t1, 2
            add t0, t0, t1
            lw t0, 0(t0)  # get the weights for this branch
            
            la t1, globalHistoryRegister
            lbu t1, 0(t1)
            
            # update bias (x is always 1)
            lb t2, 0(t0)  # get weight
            add t2, t2, a0
            sb t2, 0(t0)
            
            
            addi t0, t0, 1
            li t3, 7
            
            trainLoop:
                bltz t3, updateHistory
                
                srl t4, t1, t3
                andi t4, t4, 1
                
                # convert 0/1 to -1/1
                slli t4, t4, 1
                addi t4, t4, -1
                
                # update weight
                lb t2, 0(t0)
                mul t4, t4, a0  # actual * Xi
                add t2, t2, t4
                sb t2, 0(t0)
                
                addi t0, t0, 1
                addi t3, t3, -1
                j trainLoop
                
            
        updateHistory:
            la t0, globalHistoryRegister
            lbu t1, 0(t0)
            
            srli t1, t1, 1
            
            bltz a0, storeHistory
            ori t1, t1, 0x80
            
       storeHistory:
           sb t1, 0(t0)
           
           la t0, activeBranch
           li t1, -1
           sb t1, 0(t0)
       
       trainPredictorDone:
           ret
              
                 
            
        
          
            
        
        
    
    
    
    
# -----------------------------------------------------------------------------
# insertSetupInstructions (helper):
#
# Description:
#  	Creates and loads the following pre-branch setup instructions into the modified array for a given branch id:
#	addi a0, zero, BRANCH ID - load the branch id of this instruction as an argument
#	lui a1, a1, activeBranch[31:12] - provide upper half of the absolute address of the active_branch global variable
#	addi a1, zero, activeBranch[11:0] - provide lower half of the absolute address of the active_branch global variable  
#	sw a0, 0(a1) - store the branch id to the active_branch global variable
#	lui t0,  makePrediction[31:12] - provide upper half of the absolute address of the makePrediction label
#	addi t0, t0, makePrediction[11:0] - provide lower half of the absolute address of the makePrediction label
#	jalr t0 - jump to make_prediction label
#
# Arguments:
# 	a0: Pointer to the location in modifiedInstructionsArray to store the sequence of setup instructions
#	a1: Branch id
#	
# Returns:
# 	None
#
# Register Usage:
#	t0, t1: Instruction bases/ intermediate values
#	t2: leftmost 20 bits of an address
#	t3: rightmost 12 bits of an address
#	a0: address in  modifiedInstructionsArray to store instruction to
#	
# -----------------------------------------------------------------------------		
insertSetupInstructions:

	# create the addi instruction to load the branch id into a0: 0x[3 byte id]00513
	li t1, 0x00000513 # addi base for rd = a0, r1 = zero
	slli t0, a1, 20
	or t0, t1, t0
	sw t0, 0(a0)
	addi a0, a0, 4 # move to next word in the modified instructions array

	# Create lui and addi instruction combination for the activeBranch function label
	la t0, activeBranch
	srli t2, t0, 12 # cut off the rightmost 12 bits of activeBranch address for lui
	slli t3, t0, 20 # cut off the leftmost 20 bits of activeBranch address for addi

	# Check if there is a 1 in the 11 bit of t3 (the sign bit)
	li t0, 0x80000000
	and t0, t0, t3
	beqz t0, continue_active_branch

	# If there is a sign bit, modify the lui instruction so that the addition results in the correct address when the addi immediate is negative
	addi t2, t2, 1

	continue_active_branch:
	slli t2, t2, 12 #shift lui immediate into position
	li t1 0x000005b7 # lui base for rd = a1
	or t0, t1, t2 # create full lui instruction
	sw t0, 0(a0) # store lui instruction
	addi a0, a0, 4 # move to next word in the modified instructions array

	li t1, 0x00058593 # addi base for rd = a1, r1 = a1
	or t0, t3, t1 # create full addi instruction
	sw t0, 0(a0) # store addi instruction
	addi a0, a0, 4 # move to next word in the modified instructions array

	# Create store instruction to store branch id (in a0) into active_branch global variable (in a1)
	li t0, 0x00a5a023 # sw a0, 0(a1)
	sw t0, 0(a0)
	addi a0, a0, 4 # move to next word in the modified instructions array

	# Create lui and addi instruction combination for the makePrediction function label
	la t0, makePrediction
	srli t2, t0, 12 # cut off the rightmost 12 bits of makePrediction address for lui
	slli t3, t0, 20 # cut off the leftmost 20 bits of makePrediction address for addi

	# Check if there is a 1 in the 11 bit of t3 (the sign bit)
	li t0, 0x80000000
	and t0, t0, t3
	beqz t0, continue_make_prediction

	# If there is a sign bit, modify the lui instruction so that the addition results in the correct address when the addi immediate is negative
	addi t2, t2, 1

	continue_make_prediction:
	slli t2, t2, 12 #shift lui immediate into position
	li t1 0x000002b7 # lui base for rd = t0
	or t0, t1, t2 # create full lui instruction
	sw t0, 0(a0) # store lui instruction
	addi a0, a0, 4 # move to next word in the modified instructions array

	li t1, 0x00028293 # addi base for rd = t0, r1 = t0
	or t0, t3, t1 # create full addi instruction
	sw t0, 0(a0) # store addi instruction
	addi a0, a0, 4 # move to next word in the modified instructions array

	# create jalr (jump and link register) to absolute address of the makePrediction function
	li t0 0x000280e7 # jalr, t0
	sw t0, 0(a0)
	
	ret

	
# -----------------------------------------------------------------------------
# insertResolveInstructions (helper):
#
# Description:
#  	Creates and loads branch fallthrough OR branch target instructions into the modified array for a given branch id:
# 	if branch fallthrough: addi a0, zero, -1 - indicate branch not taken, OR if branch target: addi a0, zero, 1 - indicate branch taken
# 	lui t0, trainPredictor[31:12] - provide upper half of the absolute address of the trainPredictor label
# 	addi t0, t0, trainPredictor[11:0] - provide lower half of the absolute address of the trainPredictor label
# 	jalr t0 - jump to trainPredictor label
#
# Arguments:
# 	a0: Pointer to the location in modifiedInstructionsArray to store the sequence of fallthrough OR target instructions
#	a1: 0 if resolving a fallthrough or 1 if resolving a branch target
#	
# Returns:
# 	None
#
# Register Usage:
#	t0, t1: Instruction bases/ intermediate values
#	t2: leftmost 20 bits of an address
#	t3: rightmost 12 bits of an address
#	a0: address in  modifiedInstructionsArray to store instruction to
#	
# -----------------------------------------------------------------------------		
insertResolveInstructions:

	bnez a1, target_addi
	# Create addi a0, zero, -1 instruction to indicate branch not taken
	li t0, 0xfff00513 # addi a0, zero, -1
	sw t0, 0(a0)
	addi a0, a0, 4
	j end_addi

	target_addi:
	# Create addi a0, zero, 1 instruction to indicate branch taken
	li t0, 0x00100513 # addi a0, zero, 1
	sw t0, 0(a0)
	addi a0, a0, 4

	end_addi:
	# Create lui and addi instruction combination for the trainPredictor function label
	la t0, trainPredictor
	srli t2, t0, 12 # cut off the rightmost 12 bits of trainPredictor address for lui
	slli t3, t0, 20 # cut off the leftmost 20 bits of trainPredictor address for addi

	# Check if there is a 1 in the 11 bit of t3 (the sign bit)
	li t0, 0x80000000
	and t0, t0, t3
	beqz t0, continue_train_predictor

	# If there is a sign bit, modify the lui instruction so that the addition results in the correct address when the addi immediate is negative
	addi t2, t2, 1

	continue_train_predictor:
	slli t2, t2, 12 #shift lui immediate into position
	li t1 0x000002b7 # lui base for rd = t0
	or t0, t1, t2 # create full lui instruction
	sw t0, 0(a0) # store lui instruction
	addi a0, a0, 4 # move to next word in the modified instructions array

	li t1, 0x00028293 # addi base for rd = t0, r1 = t0
	or t0, t3, t1 # create full addi instruction
	sw t0, 0(a0) # store addi instruction
	addi a0, a0, 4 # move to next word in the modified instructions array

	# create jalr (jump and link register) to absolute address of the trainPredictor function
	li t0 0x000280e7 # jalr, t0
	sw t0, 0(a0)
	
	ret

# ----------------------------------------------------------------------------
# getJalImm (helper):
#
# Description:
# 	Takes a UJ-type jump instruction (jal), and extracts the sign-extended immediate.
#
# Arguments:
# 	a0: a UJ (jal) instruction word
#
# Returns:
#	a0: sign extended immediate
#
# Register Usage:
#
# -----------------------------------------------------------------------------
getJalImm:

ret
# ----------------------------------------------------------------------------
# setJalImm (helper):
#
# Description:
# 	Takes an immediate value and UJ-type jal instruction and sets the immediate in the instruction.
#
# Arguments:
# 	a0: a UJ (jal) instruction word
# 	a1: the immediate value to set
#
# Returns:
#	a0: the modified jal instruction with the new immediate
#
# Register Usage:
#
# -----------------------------------------------------------------------------
setJalImm:

ret	
# ----------------------------------------------------------------------------
# getBranchImm (helper):
#
# Description:
# 	Takes a SB-type branch instruction and extracts the sign-extended immediate.
#
# Arguments:
# 	a0: an SB (branch) instruction word
#
# Returns:
#	a0: a sign extended immediate
#
# Register Usage:
#	t0: immediate value accumulator
#	t1: mask register
#	t2: temporary storage for masked values
#	t3: temporary storage for shifted values
# -----------------------------------------------------------------------------
getBranchImm:
	li	t0, 0		# initial immediate value
	
	li	t1, 0xF00	# mask for imm[4:1]
	and	t2, a0, t1	# get bit 1-4 for immediate value
	srli	t3, t2, 7	# put bit 1-4 in place to set
	or	t0, t0, t3	# set bit 1-4 in immediate value
	
	li	t1, 0x7E000000	# mask for imm[10:5]
	and	t2, a0, t1	# get bit 5-10 for immediate value
	srli	t3, t2, 20	# put bit 5-10 in place to set
	or	t0, t0, t3	# set bit 5-10 in immediate value
	
	li 	t1, 0x80	# mask for imm[11]
	and	t2, a0, t1	# get bit 11 for immediate value
	slli	t3, t2, 4	# put bit 11 in place to set
	or	t0, t0, t3	# set bit 11 in immediate value
	
	li 	t1, 0x80000000	# mask for imm[12]
	and	t2, a0, t1	# get bit 12 for immediate value
	srli	t3, t2, 19	# put bit 12 in place to set
	or	t0, t0, t3	# set bit 12 in immediate value
	
	srli	t2, t2, 31	# getting left most bit as a value
	beqz 	t2, getBranchImmExit # branch if left most bit is not set
	
	li	t1, 0xFFFFE000	# mask for sign extension
	or	t0, t0, t1	# sign extend immediate value if left most bit is set
	
	getBranchImmExit:
	mv	a0, t0	# sign extended immediate as return value
	ret


# ----------------------------------------------------------------------------
# setBranchImm (helper):
#
# Description:
# 	Takes an immediate value and SB-type branch instruction and sets the immediate in the instruction.
#
# Arguments:
# 	a0: an SB (branch) instruction word
# 	a1: the immediate value to set
#
# Returns:
#	a0: the modified instruction with the new immediate value
#
# Register Usage:
#	t0: immediate value accumulator
#	t1: mask register
#	t2: temporary storage for masked values
#	t3: temporary storage for shifted values
# -----------------------------------------------------------------------------
setBranchImm:
	# Clear existing immediate bits in the instruction
	li 	t1, 0xF00		# mask for imm[4:1]
	not	t1, t1		# invert mask to clear imm[4:1]
	and	a0, a0, t1	# clear imm[4:1] in instruction
	
	li 	t1, 0x7E000000	# mask for imm[10:5]
	not	t1, t1		# invert mask to clear imm[10:5]
	and	a0, a0, t1	# clear imm[10:5] in instruction
	
	li 	t1, 0x80		# mask for imm[11]
	not	t1, t1		# invert mask to clear imm[11]
	and	a0, a0, t1	# clear imm[11] in instruction
	
	li 	t1, 0x80000000	# mask for imm[12]
	not	t1, t1		# invert mask to clear imm[12]
	and	a0, a0, t1	# clear imm[12] in instruction

	# Set new immediate bits in the instruction
	li 	t1, 0x1E	# mask for imm[4:1] in immediate value
	and	t2, a1, t1	# get imm[4:1] from immediate value
	slli	t2, t2, 7	# shift to position 7-10
	or	a0, a0, t2	# set imm[4:1] in instruction
	
	li 	t1, 0x7E0	# mask for imm[10:5] in immediate value
	and	t2, a1, t1	# get imm[10:5] from immediate value
	slli	t2, t2, 20	# shift to position 25-30
	or	a0, a0, t2	# set imm[10:5] in instruction
	
	li 	t1, 0x800	# mask for imm[11] in immediate value
	and	t2, a1, t1	# get imm[11] from immediate value
	srli	t2, t2, 4	# shift to position 7
	or	a0, a0, t2	# set imm[11] in instruction
	
	li 	t1, 0x1000	# mask for imm[12] in immediate value
	and	t2, a1, t1	# get imm[12] from immediate value
	slli	t2, t2, 19	# shift to position 31
	or	a0, a0, t2	# set imm[12] in instruction
	
	ret			# return modified instruction

# ----------------------------------------------------------------------------
# printResults (helper):
#
# Description:
#	Prints the modifiedInstructionsArray, the weights for each branch, and accuracy 
#	statistics. Should be called as the final step in the solution.
#
# Arguments:
# 	a0: Pointer to modifiedInstructionsArray 
# 	a1: Max branch Id
#	a2: Total branch instructions executed
#	a3: Total correct predictions
#
# Returns:
#	None
#
# Register Usage:
#	s0-s3: Saving arguments
#	s4: patternHistoryTable
#	s5: branch id
#	t0: -1
#	f0, f1, f2, f3, fa0: floating point registers used to calculate and print branch accuracy
#	
# -----------------------------------------------------------------------------
printResults:
	addi sp, sp, -28
	sw s0, 0(sp)
	sw s1, 4(sp)
	sw s2, 8(sp)
	sw s3, 12(sp)
	sw s4, 16(sp)
	sw s5, 20(sp)
	sw ra 24(sp)

	mv s0, a0
	mv s1, a1
	mv s2, a2
	mv s3, a3

	la a0, end_modifiedArrayStr
	jal ra, printStr

	mv a0, s0
	li a1, 1 # print the modified instructions array in hex form 
	jal ra, printIntWordArray

	la a0, end_perceptronWeights
	jal ra, printStr

	la s4, patternHistoryTable
	li s5, 0 # branch id
	print_weights_loop:
		li t0, -1
		lw s0, 0(s4) # load a perceptron
		beq t0, s0, end_print_weights_loop
		
		la a0, branchStr		
		jal ra, printStr 

		mv a0, s5
		li a7, 1 # code for print int
		ecall

		la a0, colon
		jal ra, printStr
		
		la a0, openBracket
		jal ra, printStr

		mv a0, s0
		jal ra, printWeights # call helper function in common.s

		la a0, closeBracket
		jal ra, printStr

		addi s4, s4, 4
		addi s5, s5, 1 # increase branch id
		j print_weights_loop

	end_print_weights_loop:
	
	la a0, total_branchStr
	jal ra, printStr
	
	mv a0, s2
	li a7, 1 # code for print int
	ecall # print total branches executed

	la a0, total_correctBranchStr
	jal ra, printStr

	mv a0, s3
	li a7, 1 # code for print int
	ecall # print total branches correctly predicted

	la a0, accuracyStr
	jal ra, printStr

	fmv.w.x fa0, zero
	beqz s2, print_accuracy
	fcvt.s.w  f1, s3  # Convert correct predictions (numerator) to a float, store in f1
        fcvt.s.w  f2, s2  # Convert total predictions (denominator) to a float, store in f2

        # Calculate accuracy 
        fdiv.s f0, f1, f2  # Divide f1 by f2, store the result in f0
	li t0, 100
	fcvt.s.w  f3, t0  # Convert 100 to a float, store in f3
	fmul.s fa0, f3, f0 # product is the accuracy percentage
	
	print_accuracy:
	li a7, 2 # code for print float 
	ecall 

	la a0, percent
	jal ra, printStr

	lw s0, 0(sp)
	lw s1, 4(sp)
	lw s2, 8(sp)
	lw s3, 12(sp)
	lw s4, 16(sp)
	lw s5, 20(sp)
	lw ra, 24(sp)
	addi sp, sp, 28
	ret

# ----------------------------------------------------------------------------
# printWeights (helper):
#
# Description:
#	Prints an array or weights.
#
# Arguments:
# 	a0: Pointer to an array of weights.
#
# Returns:
#	None
#
# Register Usage:
#	s0: Pointer to the array of weights
#	s1: Iterator
#	s2: Stop condition
#	t0: Location of current weight in array
#	a0: Weight value
# -----------------------------------------------------------------------------
printWeights:

	addi sp, sp, -16
	sw s0, 0(sp)
	sw s1, 4(sp)
	sw s2, 8(sp)
	sw ra, 12(sp)
	
	mv s0, a0
	li s1, 0 # iterator
	li s2, 9 # stop condition

	print_weight_loop:

	beq s1, s2, end_print_weight_loop
	
	# load weight from weight array
	add t0, s0, s1
	lb a0, 0(t0)

	li a7, 1 # code for print int
	ecall # print the weight
	
	la a0, space
	li a7, 4 # code for print string
	ecall

	addi s1, s1, 1
	j print_weight_loop

	end_print_weight_loop:
	lw s0, 0(sp)
	lw s1, 4(sp)
	lw s2, 8(sp)
	lw ra, 12(sp)
	addi sp, sp, 16

	ret

